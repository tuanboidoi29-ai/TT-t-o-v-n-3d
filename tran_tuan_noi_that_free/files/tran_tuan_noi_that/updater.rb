# encoding: UTF-8
require 'net/http'
require 'uri'
require 'openssl'
require 'json'
require 'digest'
require 'fileutils'
require 'tmpdir'
require 'base64'
require 'cgi'

module TranTuanNoiThat
  module Updater
    extend self
    # Fixed FREE update endpoints. Remove stale constants left by a previously loaded
    # updater module so hot reload can never keep the commercial manifest URL.
    remove_const(:RAW_MANIFEST_URL) if const_defined?(:RAW_MANIFEST_URL, false)
    remove_const(:API_MANIFEST_URL) if const_defined?(:API_MANIFEST_URL, false)
    RAW_MANIFEST_URL = 'https://raw.githubusercontent.com/tuanboidoi29-ai/TT-t-o-v-n-3d/main/tran_tuan_noi_that_free/update_latest.json'.freeze
    API_MANIFEST_URL = 'https://api.github.com/repos/tuanboidoi29-ai/TT-t-o-v-n-3d/contents/tran_tuan_noi_that_free/update_latest.json?ref=main'.freeze
    OPEN_TIMEOUT = 15 unless const_defined?(:OPEN_TIMEOUT, false)
    READ_TIMEOUT = 45 unless const_defined?(:READ_TIMEOUT, false)

    def check(interactive = true, automatic_install = false)
      return false if @busy
      @busy = true
      begin
        # 1.9.335: cập nhật được nạp nóng sau khi xác minh và thay file an toàn.
        manifest = fetch_manifest
        validate_manifest(manifest)
        latest = manifest.fetch('version')
        local = TranTuanNoiThat.current_version
        comparison = normalize(latest) <=> normalize(local)
        pending_changes = changed_files(manifest)
        pending_removals = removed_files_present(manifest)
        pending_removed_dirs = removed_dirs_present(manifest)
        if comparison < 0 || (comparison == 0 && pending_changes.empty? && pending_removals.empty? && pending_removed_dirs.empty?)
          UI.messagebox("Bạn đang dùng phiên bản miễn phí mới nhất: #{local}.") if interactive
          return false
        end
        # Tự tải/cài/nạp nóng khi phát hiện bản mới; chỉ trì hoãn nếu người dùng đang chạy công cụ tương tác.
        unless interactive
          model = Sketchup.active_model
          active_id = model.tools.active_tool_id rescue 0
          if active_id.to_i != 0
            Sketchup.status_text = "TRẦN TUẤN: Có bản #{latest}; sẽ tự cập nhật khi công cụ hiện tại kết thúc."
            return true
          end
          Sketchup.status_text = "TRẦN TUẤN: Đang tải và xác minh bản cập nhật #{latest}..."
          return install(manifest, true)
        end
        release_notes = manifest['notes'].to_s.strip
        release_notes = 'Có tệp cập nhật mới trên GitHub.' if release_notes.empty?
        text = if comparison == 0
          "GitHub có tệp cần đồng bộ cho bản #{latest}."
        else
          "Có bản cập nhật miễn phí #{latest} trên GitHub."
        end
        text = "#{text}\\n\\nNội dung: #{release_notes}\\n\\nTệp cần cập nhật: #{pending_changes.length}; tệp cần gỡ: #{pending_removals.length + pending_removed_dirs.length}."
        return false unless UI.messagebox("#{text}\nTải, sao lưu và nạp bản cập nhật ngay?", MB_YESNO) == IDYES
        install(manifest)
      rescue StandardError => error
        message = "Không cập nhật được:\n#{friendly_error(error)}"
        interactive ? UI.messagebox(message) : puts("[TT Update] #{message}")
        false
      ensure
        @busy = false
      end
    end

    def fetch_manifest
      errors = []
      candidates = []

      [RAW_MANIFEST_URL, API_MANIFEST_URL].each do |url|
        begin
          data = decode_json_payload(get(fresh_url(url)))
          validate_manifest(data)
          candidates << data
        rescue StandardError => error
          errors << "#{url.include?('api.github.com') ? 'API' : 'RAW'}: #{friendly_error(error)}"
        end
      end

      unless candidates.empty?
        # Ưu tiên GitHub API khi hai nguồn cùng phiên bản: RAW/CDN có thể đang giữ manifest cũ.
        # Khi version bằng nhau, phần tử cuối (API) thắng; khi khác version, chọn bản cao nhất.
        return candidates.each_with_index.max_by { |data, index| [normalize(data.fetch('version')), index] }.first
      end

      raise "Không lấy được cập nhật GitHub.\n#{errors.join("\n")}"
    end

    def validate_manifest(data)
      raise 'Nguồn cập nhật không phải bản không bản quyền.' unless data.is_a?(Hash) && data['edition'] == 'no_license' && data['license_required'] == false
      raise 'Phiên bản cập nhật không hợp lệ.' unless data['version'].to_s.match?(/\A\d+\.\d+\.\d+\z/)
      files = data['files']
      raise 'Danh sách cập nhật trống.' unless files.is_a?(Array) && !files.empty?
      paths = files.map do |item|
        raise 'Thông tin tệp không hợp lệ.' unless item.is_a?(Hash)
        path = safe_path(item['path'])
        raise 'Thiếu SHA256 kiểm tra tệp.' unless item['sha256'].to_s.match?(/\A[0-9a-f]{64}\z/)
        uri = URI.parse(item['url'].to_s)
        prefix = '/tuanboidoi29-ai/TT-t-o-v-n-3d/main/tran_tuan_noi_that_free/files/'
        raise 'Nguồn tệp không thuộc kênh cập nhật này.' unless uri.is_a?(URI::HTTPS) && uri.host == 'raw.githubusercontent.com' && uri.path == prefix + path && uri.query.nil? && uri.fragment.nil?
        path
      end
      raise 'Danh sách tệp bị trùng.' unless paths.uniq.length == paths.length

      remove_paths = Array(data['remove_files']).map do |remove_path|
        safe_path(remove_path)
      end
      raise 'Danh sách tệp cần xóa bị trùng.' unless remove_paths.uniq.length == remove_paths.length
      raise 'Tệp vừa cập nhật vừa bị yêu cầu xóa.' unless (paths & remove_paths).empty?

      remove_dirs = Array(data['remove_dirs']).map do |relative|
        safe_remove_dir(relative)
      end
      raise 'Danh sách thư mục cần xóa bị trùng.' unless remove_dirs.uniq.length == remove_dirs.length

      %w[TranTuanNoiThat.rb tran_tuan_noi_that/bootstrap.rb tran_tuan_noi_that/settings.rb tran_tuan_noi_that/updater.rb].each do |path|
        raise "Gói cập nhật thiếu #{path}" unless paths.include?(path)
      end
      true
    end

    def safe_path(path)
      clean = path.to_s
      valid = ['TranTuanNoiThat.rb', 'TT_TranTuan_UpdateLoader.rb', 'tran_tuan_noi_that/data/material_catalog.json'].include?(clean) || clean.match?(/\Atran_tuan_noi_that\/(?:[a-z0-9_]+\.rb|icons\/[a-z0-9_]+\.svg|ui\/[a-z0-9_]+\.html)\z/)
      raise 'Đường dẫn cập nhật không hợp lệ.' unless valid
      raise 'Gói cập nhật có tệp cấp phép thương mại.' if clean.match?(/licen[sc]e|commercial|payment|owner_admin/i)
      clean
    end

    def safe_remove_dir(path)
      clean = path.to_s
      allowed = [
        'tran_tuan_noi_that/library_cache',
        'tran_tuan_noi_that/data/vector_cnc'
      ]
      raise 'Thư mục cần xóa không nằm trong danh sách an toàn.' unless allowed.include?(clean)
      clean
    end

    def remove_dir_path(relative)
      clean = safe_remove_dir(relative)
      plugins = File.expand_path(Sketchup.find_support_file('Plugins'))
      target = File.expand_path(File.join(plugins, clean))
      raise 'Đường dẫn thư mục nằm ngoài Plugins.' unless target.start_with?(plugins + File::SEPARATOR)
      target
    end

    def install_path(relative)
      clean = safe_path(relative)
      plugins = File.expand_path(Sketchup.find_support_file('Plugins'))
      target = File.expand_path(File.join(plugins, clean))
      raise 'Đường dẫn nằm ngoài Plugins.' unless target.start_with?(plugins + File::SEPARATOR)
      target
    end

    def changed_files(manifest)
      manifest.fetch('files').select do |item|
        target = install_path(item.fetch('path'))
        !File.file?(target) || Digest::SHA256.file(target).hexdigest != item.fetch('sha256')
      end
    end

    def removed_files_present(manifest)
      Array(manifest['remove_files']).select do |relative|
        File.file?(install_path(relative))
      end
    end

    def removed_dirs_present(manifest)
      Array(manifest['remove_dirs']).select do |relative|
        File.directory?(remove_dir_path(relative))
      end
    end

    def install(manifest, silent = false)
      validate_manifest(manifest)
      raise 'Không cài lùi phiên bản.' if (normalize(manifest['version']) <=> normalize(TranTuanNoiThat.current_version)) < 0
      stage = Dir.mktmpdir('tt_update_')
      backups = []
      begin
        items = changed_files(manifest)
        # Download and verify every changed file before touching installed files.
        items.each do |item|
          relative = safe_path(item.fetch('path'))
          bytes = download_verified(item.fetch('url'), item.fetch('sha256'), relative)
          path = File.join(stage, relative)
          FileUtils.mkdir_p(File.dirname(path))
          File.binwrite(path, bytes)
        end

        backup_root = File.join(TranTuanNoiThat::ROOT, 'backup', "#{Time.now.strftime('%Y%m%d_%H%M%S')}_#{Process.pid}")
        items.each do |item|
          relative = item.fetch('path')
          target = install_path(relative)
          backup = File.join(backup_root, relative)
          existed = File.file?(target)
          if existed
            FileUtils.mkdir_p(File.dirname(backup))
            FileUtils.cp(target, backup)
          end
          backups << [target, backup, existed]
          FileUtils.mkdir_p(File.dirname(target))
          FileUtils.cp(File.join(stage, relative), target)
        end

        Array(manifest['remove_files']).each do |relative|
          relative = safe_path(relative)
          target = install_path(relative)
          next unless File.file?(target)
          backup = File.join(backup_root, relative)
          FileUtils.mkdir_p(File.dirname(backup))
          FileUtils.cp(target, backup)
          backups << [target, backup, true]
          FileUtils.rm_f(target)
        end

        Array(manifest['remove_dirs']).each do |relative|
          target = remove_dir_path(relative)
          next unless File.directory?(target)
          backup = File.join(backup_root, relative)
          FileUtils.mkdir_p(File.dirname(backup))
          FileUtils.cp_r(target, backup)
          backups << [target, backup, true, :directory]
          FileUtils.rm_rf(target)
        end

        verify_release_version(manifest, stage)

        # Xác minh bootstrap thực tế tại thư mục plugin trước khi nạp nóng.
        # Tránh trường hợp SketchUp đang giữ ROOT từ bản cài khác và vô tình chạy bootstrap cũ.
        bootstrap_item = manifest.fetch('files').find { |item| item['path'] == 'tran_tuan_noi_that/bootstrap.rb' }
        raise 'Manifest thiếu bootstrap.rb.' unless bootstrap_item
        installed_bootstrap = File.join(TranTuanNoiThat::ROOT, 'bootstrap.rb')
        raise "Không tìm thấy bootstrap mới tại #{installed_bootstrap}." unless File.file?(installed_bootstrap)
        installed_sha = Digest::SHA256.file(installed_bootstrap).hexdigest
        raise "Bootstrap tại thư mục đang chạy không khớp SHA256 manifest (#{installed_sha}). Kiểm tra bản cài trùng thư mục." unless installed_sha == bootstrap_item.fetch('sha256')
        # Dọn tệp Trải Tấm cũ trước khi khởi động lại runtime.
        FileUtils.rm_f(File.join(TranTuanNoiThat::ROOT, 'unfolding.rb'))
        FileUtils.rm_f(File.join(TranTuanNoiThat::ROOT, 'icons', 'unfolding.svg'))

        # Nạp nóng trong phiên hiện tại: bootstrap reset runtime cũ, load lại module
        # theo thứ tự và đồng bộ menu/toolbar đang tồn tại.
        load(File.join(TranTuanNoiThat::ROOT, 'bootstrap.rb'))
        loaded_version = TranTuanNoiThat.current_version.to_s
        raise "Bootstrap sau cập nhật đang ở #{loaded_version}, mong đợi #{manifest['version']}." unless loaded_version == manifest['version'].to_s

        # Nạp nóng đồng bộ ngay trong lượt cài đặt; không chờ timer khởi động.
        raise 'Bootstrap thiếu hàm reload_runtime.' unless TranTuanNoiThat.respond_to?(:reload_runtime)
        raise 'Bootstrap thiếu hàm install_ui.' unless TranTuanNoiThat.respond_to?(:install_ui)
        raise 'Không thể nạp lại các mô-đun sau cập nhật.' unless TranTuanNoiThat.reload_runtime
        raise 'Không thể đồng bộ menu/toolbar sau cập nhật.' unless TranTuanNoiThat.install_ui
        TranTuanNoiThat.instance_variable_set(:@auto_load_started, true)
        TranTuanNoiThat.instance_variable_set(:@booted_once, true)
        TranTuanNoiThat.instance_variable_set(:@restart_required, false)

        runtime_error = TranTuanNoiThat.last_runtime_error.to_s
        raise "Nạp nóng gặp lỗi mô-đun: #{runtime_error}" unless runtime_error.empty?
        raise 'Không nạp được Updater mới.' unless TranTuanNoiThat.const_defined?(:Updater, false)

        TranTuanNoiThat.save_setting('installed_version', manifest['version'])
        append_update_history('release', manifest['files'])
        TranTuanNoiThat.instance_variable_set(:@restart_required, false)
        if silent
          Sketchup.status_text = "TRẦN TUẤN: Đã tự cập nhật và nạp nóng phiên bản #{manifest['version']}."
          puts "[TT auto update] Installed and hot-reloaded #{manifest['version']}"
        else
          UI.messagebox(
            "Đã cập nhật và NẠP NGAY phiên bản #{manifest['version']} trong SketchUp đang mở.\n" \
            "Đã xác minh SHA256, sao lưu bản cũ và nạp lại mô-đun/menu/toolbar.\n" \
            "Không cần đóng SketchUp hoặc gỡ plugin."
          )
        end
        true
      rescue StandardError, ScriptError => error
        rollback_errors = []
        backups.reverse_each do |target, backup, existed, kind|
          begin
            if kind == :directory
              FileUtils.rm_rf(target)
              if existed && File.directory?(backup)
                FileUtils.mkdir_p(File.dirname(target))
                FileUtils.cp_r(backup, target)
              end
            else
              existed ? FileUtils.cp(backup, target) : FileUtils.rm_f(target)
            end
          rescue StandardError => rollback_error
            rollback_errors << "#{target}: #{rollback_error.message}"
          end
        end
        unless backups.empty?
          begin
            load(File.join(TranTuanNoiThat::ROOT, 'bootstrap.rb'))
          rescue StandardError, ScriptError => reload_error
            rollback_errors << reload_error.message
          end
        end
        detail = rollback_errors.empty? ? 'Tệp cũ được giữ hoặc khôi phục.' : "Cần mở lại SketchUp/khôi phục từ thư mục backup: #{rollback_errors.join('; ')}"
        raise "#{error.message}\n#{detail}"
      ensure
        FileUtils.remove_entry(stage) if stage && File.directory?(stage)
      end
    end

    def verify_release_version(manifest, stage)
      version = manifest.fetch('version').to_s
      checks = {
        'tran_tuan_noi_that/bootstrap.rb' => /VERSION\s*=\s*['"]#{Regexp.escape(version)}['"]/,
        'TranTuanNoiThat.rb' => /ext\.version\s*=\s*['"]#{Regexp.escape(version)}['"]/
      }
      checks.each do |relative, pattern|
        staged = File.join(stage, relative)
        source = File.file?(staged) ? staged : install_path(relative)
        raise "Thiếu tệp kiểm tra phiên bản #{relative}." unless File.file?(source)
        raise "Phiên bản trong #{relative} không khớp #{version}." unless pattern.match?(File.read(source))
      end
      true
    end

    def normalize(version)
      version.to_s.split('.').map(&:to_i).values_at(0, 1, 2).map { |v| v || 0 }
    end
    def download_verified(url, expected, relative)
      errors = []
      candidate_urls(url).each do |candidate|
        # Retry each independent mirror twice with a fresh cache-busting URL.
        2.times do |attempt|
          begin
            request_url = attempt.zero? ? candidate : fresh_url(candidate)
            bytes = download_bytes(request_url)
            digest = Digest::SHA256.hexdigest(bytes).downcase
            return bytes if digest == expected.to_s.downcase
            errors << "#{URI.parse(candidate).host}: SHA không khớp (lần #{attempt + 1})"
          rescue StandardError => error
            host = (URI.parse(candidate).host rescue 'nguồn tải')
            message = friendly_error(error)
            # GitHub API 403 is a rate-limit/permission fallback failure; keep trying mirrors.
            errors << "#{host}: #{message} (lần #{attempt + 1})"
          end
          sleep(0.35) if attempt.zero?
        end
      end
      raise "Không tải được #{relative} sau khi thử các nguồn dự phòng.\n#{errors.uniq.join("\n")}"
    end

    def candidate_urls(url)
      list = [fresh_url(url)]
      begin
        uri = URI.parse(url)
        if uri.host == 'raw.githubusercontent.com'
          parts = uri.path.sub(%r{\A/}, '').split('/')
          if parts.length >= 4
            owner, repo, ref = parts.shift(3)
            path = parts.join('/')
            # GitHub browser route and jsDelivr are independent mirrors.
            github_raw = "https://github.com/#{owner}/#{repo}/raw/refs/heads/#{ref}/#{path}"
            list << fresh_url(github_raw)
            jsdelivr = "https://cdn.jsdelivr.net/gh/#{owner}/#{repo}@#{ref}/#{path}"
            list << fresh_url(jsdelivr)
            raw_githack = "https://raw.githack.com/#{owner}/#{repo}/#{ref}/#{path}"
            list << fresh_url(raw_githack)
          end
        end
      rescue StandardError
        nil
      end
      api = raw_to_api(url)
      list << fresh_url(api) if api
      list.uniq
    end

    def raw_to_api(url)
      uri = URI.parse(url)
      return nil unless uri.host == 'raw.githubusercontent.com'
      parts = uri.path.sub(%r{\A/}, '').split('/')
      return nil if parts.length < 4
      owner = parts.shift
      repo = parts.shift
      ref = parts.shift
      path = parts.join('/')
      "https://api.github.com/repos/#{owner}/#{repo}/contents/#{path}?ref=#{CGI.escape(ref)}"
    rescue StandardError
      nil
    end

    def download_bytes(url)
      body = get(url)
      uri = URI.parse(url)
      if uri.host == 'api.github.com' && uri.path.include?('/contents/')
        parsed = JSON.parse(body)
        if parsed.is_a?(Hash) && parsed['content'] && parsed['encoding'].to_s.downcase == 'base64'
          return Base64.decode64(parsed['content'].to_s)
        end
      end
      body
    end

    def decode_json_payload(body)
      parsed = JSON.parse(body)
      if parsed.is_a?(Hash) && parsed['content'] && parsed['encoding'].to_s.downcase == 'base64'
        JSON.parse(Base64.decode64(parsed['content'].to_s))
      else
        parsed
      end
    end

    def fresh_url(url)
      separator = url.to_s.include?('?') ? '&' : '?'
      "#{url}#{separator}tt_cache=#{Time.now.to_i}_#{rand(1_000_000)}"
    end

    def get(url, limit = 4)
      raise 'Quá nhiều lần chuyển hướng.' if limit <= 0
      uri = URI.parse(url)
      raise 'Chỉ cho phép cập nhật HTTPS.' unless uri.is_a?(URI::HTTPS)
      raise 'Máy chủ cập nhật không hợp lệ.' unless %w[raw.githubusercontent.com github.com cdn.jsdelivr.net raw.githack.com api.github.com].include?(uri.host)

      headers = {
        'User-Agent' => 'TranTuanNoiThat-SketchUp/1.9.668',
        'Cache-Control' => 'no-cache, no-store, max-age=0',
        'Pragma' => 'no-cache',
        'Accept-Encoding' => 'identity'
      }
      if uri.host == 'api.github.com'
        headers['Accept'] = 'application/vnd.github+json'
        headers['X-GitHub-Api-Version'] = '2022-11-28'
      end

      request = Net::HTTP::Get.new(uri.request_uri, headers)
      response = Net::HTTP.start(
        uri.host,
        uri.port,
        use_ssl: true,
        open_timeout: 15,
        read_timeout: 45
      ) { |http| http.request(request) }

      if response.is_a?(Net::HTTPRedirection)
        location = response['location']
        raise 'Máy chủ chuyển hướng nhưng thiếu địa chỉ.' if location.to_s.empty?
        return get(URI.join(uri, location).to_s, limit - 1)
      end

      raise "Máy chủ trả về HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
      response.body
    end


    PATCH_MANIFEST_URL = 'https://raw.githubusercontent.com/tuanboidoi29-ai/TT-t-o-v-n-3d/main/tran_tuan_noi_that_free/patch_manifest.json'.freeze unless const_defined?(:PATCH_MANIFEST_URL, false)

    def fetch_patch_manifest
      data = JSON.parse(get(fresh_url(PATCH_MANIFEST_URL)))
      raise 'Manifest bản vá không hợp lệ.' unless data.is_a?(Hash) && data['schema'] == 1 && data['patches'].is_a?(Array)
      seen = []
      data['patches'].each do |item|
        raise 'Mục bản vá không hợp lệ.' unless item.is_a?(Hash)
        path = safe_path(item['path'])
        raise 'Thiếu SHA256 bản vá.' unless item['sha256'].to_s.match?(/\A[0-9a-f]{64}\z/)
        raise 'Thiếu mã bản vá.' if item['id'].to_s.empty?
        uri = URI.parse(item['url'].to_s)
        prefix = '/tuanboidoi29-ai/TT-t-o-v-n-3d/main/tran_tuan_noi_that_free/files/'
        raise 'URL bản vá không an toàn.' unless uri.is_a?(URI::HTTPS) && uri.host == 'raw.githubusercontent.com' && uri.path == prefix + path && uri.query.nil? && uri.fragment.nil?
        raise 'Bản vá bị trùng đường dẫn.' if seen.include?(path)
        seen << path
      end
      data
    end

    def check_patches(interactive = true)
      return false if @patch_busy
      @patch_busy = true
      begin
        manifest = fetch_patch_manifest
        pending = manifest['patches'].select do |item|
          target = install_path(item.fetch('path'))
          !File.file?(target) || Digest::SHA256.file(target).hexdigest != item.fetch('sha256')
        end
        if pending.empty?
          UI.messagebox('Các bản vá công cụ đang ở trạng thái mới nhất.') if interactive
          return false
        end
        unless interactive
          Sketchup.status_text = "TRẦN TUẤN: Có #{pending.length} bản vá công cụ."
          return true
        end
        labels = pending.map { |item| "#{item['name'] || item['id']} (#{item['version'] || 'bản vá'})" }.join("\\n")
        return false unless UI.messagebox("Có #{pending.length} bản vá công cụ:\\n#{labels}\\n\\nTải, xác minh SHA256, sao lưu và áp dụng ngay?", MB_YESNO) == IDYES
        apply_patches(pending)
      rescue StandardError => error
        UI.messagebox("Không cập nhật được bản vá:\\n#{friendly_error(error)}") if interactive
        puts("[TT Patch] #{error.class}: #{error.message}")
        false
      ensure
        @patch_busy = false
      end
    end

    def apply_patches(items)
      stage = Dir.mktmpdir('tt_patch_')
      backups = []
      begin
        items.each do |item|
          relative = safe_path(item.fetch('path'))
          bytes = download_verified(item.fetch('url'), item.fetch('sha256'), relative)
          staged = File.join(stage, relative)
          FileUtils.mkdir_p(File.dirname(staged))
          File.binwrite(staged, bytes)
        end
        backup_root = File.join(TranTuanNoiThat::ROOT, 'backup', "patch_#{Time.now.strftime('%Y%m%d_%H%M%S')}_#{Process.pid}")
        items.each do |item|
          relative = safe_path(item.fetch('path'))
          target = install_path(relative)
          backup = File.join(backup_root, relative)
          existed = File.file?(target)
          if existed
            FileUtils.mkdir_p(File.dirname(backup))
            FileUtils.cp(target, backup)
          end
          backups << [target, backup, existed]
          FileUtils.mkdir_p(File.dirname(target))
          FileUtils.cp(File.join(stage, relative), target)
        end
        items.each do |item|
          target = install_path(item.fetch('path'))
          raise "SHA256 sau khi cài không khớp: #{item['path']}" unless Digest::SHA256.file(target).hexdigest == item.fetch('sha256')
        end
        # Chỉ nạp lại các module được vá; không đổi VERSION của toàn hệ thống.
        items.each do |item|
          relative = item.fetch('path')
          next unless relative.start_with?('tran_tuan_noi_that/') && relative.end_with?('.rb') && relative.count('/') == 1
          load(install_path(relative))
        end
        append_update_history('patch', items)
        UI.messagebox("Đã áp dụng #{items.length} bản vá công cụ.\\nĐã xác minh SHA256 và sao lưu bản cũ.\\nPhiên bản hệ thống vẫn là #{TranTuanNoiThat.current_version}.")
        true
      rescue StandardError, ScriptError => error
        failures = []
        backups.reverse_each do |target, backup, existed|
          begin
            existed ? FileUtils.cp(backup, target) : FileUtils.rm_f(target)
          rescue StandardError => rollback_error
            failures << rollback_error.message
          end
        end
        append_update_history('patch_rollback', items, error.message) rescue nil
        detail = failures.empty? ? 'Đã khôi phục các tệp cũ.' : "Lỗi khôi phục: #{failures.join('; ')}"
        raise "#{error.message}\\n#{detail}"
      ensure
        FileUtils.remove_entry(stage) if stage && File.directory?(stage)
      end
    end

    def append_update_history(kind, items, error = nil)
      folder = File.join(TranTuanNoiThat::ROOT, 'data')
      FileUtils.mkdir_p(folder)
      path = File.join(folder, 'update_history.json')
      rows = File.file?(path) ? JSON.parse(File.read(path, encoding: 'UTF-8')) : []
      rows = [] unless rows.is_a?(Array)
      rows << {
        'time' => Time.now.strftime('%Y-%m-%d %H:%M:%S'),
        'kind' => kind,
        'system_version' => TranTuanNoiThat.current_version,
        'items' => Array(items).map { |item| {'id' => item['id'], 'path' => item['path'], 'version' => item['version']} },
        'error' => error.to_s
      }
      rows = rows.last(100)
      File.write(path, JSON.pretty_generate(rows), mode: 'w:UTF-8')
      true
    end

    def friendly_error(error)
      case error
      when Net::OpenTimeout, Net::ReadTimeout
        'Kết nối GitHub quá thời gian.'
      when SocketError
        'Không phân giải được địa chỉ GitHub.'
      else
        error.message.to_s.empty? ? error.class.to_s : error.message.to_s
      end
    end

  end
end
