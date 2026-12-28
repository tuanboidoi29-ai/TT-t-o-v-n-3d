# encoding: UTF-8
require 'sketchup.rb'
require 'json'
require 'fileutils'
require 'tmpdir'
require 'digest'
require 'base64'
require 'cgi'

module TranTuanNoiThat
  ROOT = __dir__.freeze unless const_defined?(:ROOT, false)
  NAME = 'TRẦN TUẤN NỘI THẤT'.freeze unless const_defined?(:NAME, false)
  # slat_wall_tool.rb is actively maintained and versioned through the manifest.
  # Do not pin it to the obsolete 1.9.215 baseline.
  remove_const(:LOCKED_FEATURE_BASELINES) if const_defined?(:LOCKED_FEATURE_BASELINES, false)
  LOCKED_FEATURE_BASELINES = {}.freeze unless const_defined?(:LOCKED_FEATURE_BASELINES, false)

  remove_const(:VERSION) if const_defined?(:VERSION, false)
  VERSION = '1.9.727'.freeze

  class << self
    def setting(key, default = nil)
      Sketchup.read_default(NAME, key.to_s, default)
    end

    def save_setting(key, value)
      Sketchup.write_default(NAME, key.to_s, value)
    end

    def current_version
      VERSION.to_s
    end

    # Từ 1.9.284 không còn cơ chế bật/tắt từng tính năng.
    # Giữ method để tương thích code cũ nhưng mọi tính năng luôn được bật.
    def feature_enabled?(_feature = nil)
      true
    end

    def feature_validation_proc(_feature = nil)
      proc { MF_ENABLED }
    end

    # Load the included Ruby source explicitly, including when reloading.
    # Ghi lại chính xác file/lỗi để updater không chỉ báo "nạp thất bại" chung chung.
    def runtime_load(stem)
      path = File.join(ROOT, stem.to_s + '.rb')
      unless File.file?(path)
        # Tương thích ngược: một số bootstrap cũ còn sót trong phiên SketchUp
        # có thể yêu cầu unfolding.rb dù tính năng đã bị gỡ khỏi bản hiện hành.
        # Không coi mô-đun đã nghỉ hưu là lỗi nạp runtime.
        if stem.to_s == 'unfolding'
          remove_const(:Unfolding) if const_defined?(:Unfolding, false)
          FileUtils.rm_f(File.join(ROOT, 'icons', 'unfolding.svg'))
          puts '[TT runtime_load] Bỏ qua mô-đun đã gỡ: unfolding'
          return true
        end
        @last_runtime_error = "#{stem}: thiếu file #{path}"
        return false
      end

      # Ghi mốc trước/sau từng module để tìm chính xác file làm SketchUp dừng đột ngột.
      log_runtime_diagnostic('MODULE_BEGIN', stem) if respond_to?(:log_runtime_diagnostic)
      load(path)
      log_runtime_diagnostic('MODULE_OK', stem) if respond_to?(:log_runtime_diagnostic)
      true
    rescue StandardError, ScriptError => error
      @last_runtime_error = "#{stem}: #{error.class}: #{error.message}"
      puts "[TT runtime_load #{stem}] #{error.class}: #{error.message}"
      log_runtime_diagnostic('MODULE', @last_runtime_error) if respond_to?(:log_runtime_diagnostic)
      false
    end

    def last_runtime_error
      @last_runtime_error.to_s
    end

    def restart_required?
      !!@restart_required
    end

    def refresh_feature_commands
      # Xóa hiệu lực các validation proc cũ do cơ chế Bật/Tắt tính năng để lại.
      # Chỉ chạm các command từng có feature flag; command đã gỡ vẫn giữ trạng thái riêng.
      return false unless @toolbar

      feature_titles = [
        'Vẽ Ván',
        'Tạo Khối BOX',
        'Vẽ Ngăn Kéo',
        'Bo Cong Khối',
        'Co Giãn Khối MODE',
        'Xoay Vân Ván',
        'Xuất Layout'
      ]

      @toolbar.each do |item|
        next unless item.is_a?(UI::Command)
        next unless feature_titles.include?(item.tooltip.to_s)
        item.set_validation_proc { MF_ENABLED }
      end

      # Đồng bộ dữ liệu cũ về true để các bản code cũ còn sống trong phiên
      # cũng không thể làm mờ/tắt các công cụ này.
      %w[board box drawer round stretch_mode grain layout_stats].each do |feature|
        save_setting("feature_#{feature}", true)
      end

      true
    rescue StandardError => error
      puts "[TT refresh features] #{error.class}: #{error.message}"
      false
    end

    def verify_locked_features
      LOCKED_FEATURE_BASELINES.each do |filename, spec|
        path = File.join(ROOT, filename)
        raise "Thiếu file khóa #{filename}." unless File.file?(path)
        actual = Digest::SHA256.file(path).hexdigest
        expected = spec[:sha256].to_s
        next if actual == expected
        raise "Tính năng khóa #{filename} đã bị sửa ngoài chủ đích. Mong đợi #{spec[:version]} / #{expected[0,12]}, nhận #{actual[0,12]}."
      end
      true
    end

    def reset_layout_runtime
      # Drop patched singleton methods and aliases before loading the 1.9.55 chain.
      [:LayoutTechnical, :LayoutStats].each do |name|
        next unless TranTuanNoiThat.const_defined?(name, false)
        runtime = TranTuanNoiThat.const_get(name)
        runtime.finish_preview(nil) if runtime.respond_to?(:finish_preview)
        runtime.tt_cancel_preview_job if runtime.respond_to?(:tt_cancel_preview_job)
        dialog = runtime.instance_variable_get(:@dialog)
        dialog.close if dialog
        TranTuanNoiThat.send(:remove_const, name)
      end
    end

    # Lỗi khi đóng công cụ cũ không được phép chặn nạp các mô-đun mới.
    def safe_cleanup(label)
      yield
      true
    rescue StandardError, ScriptError => error
      message = "#{label}: #{error.class}: #{error.message}"
      (@runtime_warnings ||= []) << message
      puts "[TT cleanup warning] #{message}"
      log_runtime_diagnostic('CLEANUP', message) if respond_to?(:log_runtime_diagnostic)
      false
    end

    def log_runtime_diagnostic(kind, message)
      folder = File.join(ROOT, 'data')
      FileUtils.mkdir_p(folder)
      File.open(File.join(folder, 'runtime_diagnostics.log'), 'a:UTF-8') do |file|
        file.puts("[#{Time.now.strftime('%Y-%m-%d %H:%M:%S')}] #{kind}: #{message}")
      end
      true
    rescue StandardError => error
      puts "[TT diagnostic log] #{error.class}: #{error.message}"
      false
    end

    def retire_curved_block_ui
      model = Sketchup.active_model
      model.select_tool(nil) if model && defined?(CurvedBlock::Tool) && model.tools.active_tool.is_a?(CurvedBlock::Tool)
      if @curved_block_cmd
        @curved_block_cmd.set_validation_proc { MF_GRAYED }
        @curved_block_cmd.tooltip = 'Vẽ Cục Bo Cong (đã gỡ)'
        @curved_block_cmd.status_bar_text = 'Chức năng đã gỡ. Khởi động lại SketchUp để làm sạch nút cũ.'
      end
      remove_const(:CurvedBlock) if const_defined?(:CurvedBlock, false)
      FileUtils.rm_f(File.join(ROOT, 'curved_block_tool.rb'))
      FileUtils.rm_f(File.join(ROOT, 'icons', 'curved_block.svg'))
      true
    rescue StandardError => error
      puts "[TT retire CurvedBlock] #{error.class}: #{error.message}"
      false
    end

    def retire_unfolding_ui
      model = Sketchup.active_model
      if model && defined?(Unfolding::Tool) && model.tools.active_tool.is_a?(Unfolding::Tool)
        model.select_tool(nil)
      end
      if @unfolding_cmd
        @unfolding_cmd.set_validation_proc { MF_GRAYED }
        @unfolding_cmd.tooltip = 'DỰNG TRẢI TẤM NGAY (ĐÃ GỠ)'
        @unfolding_cmd.status_bar_text = 'Chức năng đã được gỡ khỏi TRẦN TUẤN NỘI THẤT.'
      end
      (@gallery_items ||= {}).delete('DỰNG TRẢI TẤM NGAY')
      remove_const(:Unfolding) if const_defined?(:Unfolding, false)
      FileUtils.rm_f(File.join(ROOT, 'unfolding.rb'))
      FileUtils.rm_f(File.join(ROOT, 'icons', 'unfolding.svg'))
      true
    rescue StandardError => error
      puts "[TT retire Unfolding] #{error.class}: #{error.message}"
      false
    end

    def retire_horizontal_link_ui
      model = Sketchup.active_model
      if model && defined?(HorizontalLink::Tool) && model.tools.active_tool.is_a?(HorizontalLink::Tool)
        model.select_tool(nil)
      end
      if defined?(HorizontalLink)
        dialog = HorizontalLink.instance_variable_get(:@dialog)
        dialog.close if dialog && dialog.respond_to?(:close)
        remove_const(:HorizontalLink)
      end
      if @horizontal_link_cmd
        @horizontal_link_cmd.set_validation_proc { MF_GRAYED }
        @horizontal_link_cmd.tooltip = 'LIÊN KẾT NGANG (ĐÃ GỠ)'
        @horizontal_link_cmd.status_bar_text = 'Chức năng LIÊN KẾT NGANG đã được gỡ. Khởi động lại SketchUp để xóa nút cũ.'
      end
      FileUtils.rm_f(File.join(ROOT, 'horizontal_link_tool.rb'))
      FileUtils.rm_f(File.join(ROOT, 'icons', 'horizontal_link.svg'))
      true
    rescue StandardError => error
      puts "[TT retire HorizontalLink] #{error.class}: #{error.message}"
      false
    end

    def reload_runtime
      @runtime_load_errors = []
      @runtime_warnings = []
      @last_runtime_error = nil
      safe_cleanup('Dọn ChatGPT cũ') { cleanup_retired_chatgpt }
      safe_cleanup('Dọn dữ liệu kệ rượu cũ') { cleanup_retired_wine_rack_data }
      safe_cleanup('Đóng CAD Walls') do
        CadWalls.close if const_defined?(:CadWalls, false) && CadWalls.respond_to?(:close)
      end
      safe_cleanup('Gỡ BIÊN DẠNG MẪU') { cleanup_retired_duc_khung }
      safe_cleanup('Dọn công cụ LED/liên hệ cũ') { cleanup_retired_led_contact }
      if const_defined?(:TamPro, false)
        safe_cleanup('Xóa highlight TamPro') { TamPro.clear_highlight if TamPro.respond_to?(:clear_highlight) }
        safe_cleanup('Đóng hộp thoại TamPro') do
          dialog = TamPro.instance_variable_get(:@dialog_thickness)
          dialog.close if dialog
        end
      end
      safe_cleanup('Gỡ Vẽ Cục Bo Cong cũ') { retire_curved_block_ui }
      safe_cleanup('Gỡ DỰNG TRẢI TẤM NGAY') { retire_unfolding_ui }
      safe_cleanup('Gỡ LIÊN KẾT NGANG') { retire_horizontal_link_ui }
      safe_cleanup('Đặt lại Layout runtime') { reset_layout_runtime }
      %w[
        board_tool
        wine_rack
        door_standard_tool
        rename_ui
        rename_tool
        board_stats_tool
        tam_pro
        bao_gia_tool
        slat_wall_tool
        box_tool
        drawer_tool
        round_tool
        board_check_tool
        stretch_mode_tool
        divide_boards
        notch_tool
        cut_block
        tag_manager
        wall_junctions
        wall_block
        cad_wall_engine
        cad_walls_ui
        cad_walls
        door_open_mark
        grain_tool
        material_reset_tool
        delete_faces_tool
        grain_material_fix
        grain_align_fix
        grain_standard_2440_fix
        grain_reload_v351_fix
        dimension_tool
        layout_stats_tool
        layout_stats_v030_patch
        layout_stats_v040_compat
        layout_stats_v040_patch
        layout_stats_v050_stable_preview
        layout_stats_v060_compact_scope
        layout_stats_v070_export_split
        layout_stats_v080_five_pages
        layout_stats_v081_cut_offset_fix
        layout_stats_v090_technical_dim
        layout_stats_v101_fast_pages
        layout_stats_v110_layout_only_dim_dedupe
        settings
        model_export_tool
        grain_board_auto
        updater
        don_dim_line
        push_block_fast_tool
        path_draw_tool
        path_array_tool
        tam_day_tool
        onclick_tool
      ].each do |stem|
        unless runtime_load(stem)
          (@runtime_load_errors ||= []) << @last_runtime_error.to_s
          puts "[TT skipped module] #{@last_runtime_error}"
        end
      end

      begin
        verify_locked_features
      rescue StandardError, ScriptError => error
        (@runtime_load_errors ||= []) << "Kiểm tra tính toàn vẹn: #{error.class}: #{error.message}"
      end

      %w[
        round_smooth_fix
        stretch_detail_fix
        stretch_auto_scan_fix
        stretch_auto_scope_fix
        stretch_window_tool
      ].each do |stem|
        unless runtime_load(stem)
          (@runtime_load_errors ||= []) << @last_runtime_error.to_s
          puts "[TT skipped patch] #{@last_runtime_error}"
        end
      end

      @last_runtime_error = (@runtime_load_errors || []).uniq.join("\n")
      true
    rescue StandardError, ScriptError => error
      @last_runtime_error = "#{error.class}: #{error.message}" if @last_runtime_error.to_s.empty?
      puts "[TT reload_runtime] #{@last_runtime_error}"
      false
    end

    def cleanup_retired_duc_khung
      begin
        if const_defined?(:DucKhung, false)
          runtime = const_get(:DucKhung)
          dialog = runtime.instance_variable_get(:@dialog)
          dialog.close if dialog && dialog.respond_to?(:close)
          model = Sketchup.active_model
          active_tool = model.tools.active_tool if model && model.respond_to?(:tools) && model.tools.respond_to?(:active_tool)
          if active_tool && runtime.const_defined?(:Tool, false) && active_tool.is_a?(runtime.const_get(:Tool))
            model.select_tool(nil)
          end
          remove_const(:DucKhung)
        end
        # Compatibility shim: older updater code checks only const_defined?(:DucKhung)
        # after hot-reloading bootstrap. Keep an empty namespace, never load the retired tool.
        const_set(:DucKhung, Module.new) unless const_defined?(:DucKhung, false)
        if @duc_khung_cmd
          @duc_khung_cmd.set_validation_proc { MF_GRAYED }
          @duc_khung_cmd.tooltip = 'BIÊN DẠNG MẪU (ĐÃ GỠ)'
          @duc_khung_cmd.status_bar_text = 'Chức năng BIÊN DẠNG MẪU đã được gỡ. Khởi động lại SketchUp để làm sạch nút cũ.'
        end
        FileUtils.rm_f(File.join(ROOT, 'duc_khung_tool.rb'))
        FileUtils.rm_f(File.join(ROOT, 'icons', 'duc_khung.svg'))
      rescue StandardError => error
        puts "[TT retire DucKhung] #{error.class}: #{error.message}"
      end
      true
    end

    def cleanup_retired_led_contact
      if const_defined?(:LedTool, false) || const_defined?(:ContactTool, false)
        Sketchup.active_model.select_tool(nil)
      end
      [:LedTool, :ContactTool].each do |name|
        next unless const_defined?(name, false)
        runtime = const_get(name)
        dialog = runtime.instance_variable_get(:@dialog)
        dialog.close if dialog
        remove_const(name)
      end
      [:@led_cmd, :@contact_cmd].each do |key|
        cmd = instance_variable_get(key)
        next unless cmd
        cmd.set_validation_proc { MF_GRAYED }
        cmd.status_bar_text = 'Đã gỡ công cụ. Mở lại SketchUp để xóa nút cũ.'
      end
      %w[led_tool.rb contact_tool.rb icons/led.svg icons/contact.svg].each do |path|
        FileUtils.rm_f(File.join(ROOT, path))
      end
      %w[led_tool contact_tool].each do |folder|
        FileUtils.rm_rf(File.join(ROOT, 'data', folder))
      end
      true
    end

    def cleanup_retired_chatgpt
      begin
        if const_defined?(:ChatGPTConnect, false)
          runtime = const_get(:ChatGPTConnect)
          runtime.close if runtime.respond_to?(:close)
          remove_const(:ChatGPTConnect)
        end

        %w[
          chatgpt_connect.rb
          chatgpt_signin.rb
          icons/chatgpt.svg
        ].each { |relative| FileUtils.rm_f(File.join(ROOT, relative)) }

        auth_root = ENV['LOCALAPPDATA'].to_s
        unless auth_root.empty?
          FileUtils.rm_f(File.join(auth_root, 'TranTuanNoiThat', 'chatgpt_auth.json'))
        end
        Sketchup.write_default(NAME, 'chatgpt_host_id', '')

        if instance_variable_defined?(:@chatgpt_cmd) && @chatgpt_cmd
          @chatgpt_cmd.tooltip = 'ChatGPT Connect (ĐÃ GỠ)'
          @chatgpt_cmd.status_bar_text = 'Chức năng ChatGPT Connect đã được xóa. Mở lại SketchUp để toolbar làm sạch.'
          @chatgpt_cmd.set_validation_proc { MF_GRAYED }
        end
      rescue StandardError => error
        puts "[TT cleanup ChatGPT] #{error.class}: #{error.message}"
      end
      true
    end

    def cleanup_retired_wine_rack_data
      begin
        FileUtils.rm_f(File.join(ROOT, 'icons', 'wine_rack.svg'))

        %w[
          wine_kind
          wine_thickness
          wine_depth
          wine_cell
          wine_frame
        ].each do |key|
          Sketchup.write_default(NAME, key, '')
        end
      rescue StandardError => error
        puts "[TT cleanup WineRack old data] #{error.class}: #{error.message}"
      end
      true
    end

    def cleanup_retired_library
      # Dọn sạch Thư viện Nội thất đã gỡ ở 1.9.123.
      begin
        FileUtils.rm_rf(File.join(ROOT, 'library_cache'))
        FileUtils.rm_f(File.join(ROOT, 'library_tool.rb'))
        FileUtils.rm_f(File.join(ROOT, 'icons', 'library.svg'))

        %w[
          library_sources_json
          library_auto_sync
          library_local_folders_json
        ].each do |key|
          Sketchup.write_default(NAME, key, key == 'library_auto_sync' ? false : '[]')
        end

        if const_defined?(:LibraryTool, false)
          remove_const(:LibraryTool)
        end

        if instance_variable_defined?(:@library_cmd) && @library_cmd
          @library_cmd.tooltip = 'Thư Viện Nội Thất (ĐÃ GỠ)'
          @library_cmd.status_bar_text = 'Chức năng Thư Viện Nội Thất đã được gỡ.'
          @library_cmd.set_validation_proc { MF_GRAYED }
        end
      rescue StandardError => error
        puts "[TT cleanup retired library] #{error.class}: #{error.message}"
      end
      true
    end

    def cleanup_retired_cabinet_door
      begin
        FileUtils.rm_f(File.join(ROOT, 'cabinet_door_tool.rb'))
        FileUtils.rm_f(File.join(ROOT, 'icons', 'cabinet_door.svg'))

        # Nếu toolbar cũ còn sống trong phiên hiện tại, biến chính command đó
        # thành Tạo Cánh Chuẩn thay vì để lại icon chết.
        if instance_variable_defined?(:@cabinet_door_cmd) && @cabinet_door_cmd
          title = 'Tạo Cánh Chuẩn'
          @cabinet_door_cmd.tooltip = title
          @cabinet_door_cmd.status_bar_text = 'P1-P2 chéo tự do · chuột làm TÂM chia · / hoặc click chia · mũi tên khóa hướng · SHIFT Dọc/Ngang · CTRL Lọt/Phủ · TAB.'
          @cabinet_door_cmd.menu_text = title if @cabinet_door_cmd.respond_to?(:menu_text=)
          icon = File.join(ROOT, 'icons', 'door_standard.svg')
          if File.file?(icon)
            @cabinet_door_cmd.small_icon = icon
            @cabinet_door_cmd.large_icon = icon
          end
        end
      rescue StandardError => error
        puts "[TT cleanup retired cabinet door] #{error.class}: #{error.message}"
      end
      true
    end

    def cleanup_retired_vector_image_cnc
      begin
        FileUtils.rm_f(File.join(ROOT, 'vector_cnc_tool.rb'))
        FileUtils.rm_f(File.join(ROOT, 'icons', 'vector_cnc.svg'))
        FileUtils.rm_rf(File.join(ROOT, 'data', 'vector_cnc'))

        if const_defined?(:VectorCNC, false)
          runtime = const_get(:VectorCNC)
          dialog = runtime.instance_variable_get(:@dialog) if runtime.respond_to?(:instance_variable_get)
          dialog.close if dialog
          remove_const(:VectorCNC)
        end

        if instance_variable_defined?(:@vector_cnc_cmd) && @vector_cnc_cmd
          @vector_cnc_cmd.tooltip = 'Chức năng CNC ảnh đã gỡ'
          @vector_cnc_cmd.status_bar_text = 'VECTOR CNC / ẢNH CNC đã được xóa. Mở lại SketchUp để toolbar làm sạch hoàn toàn.'
          @vector_cnc_cmd.set_validation_proc { MF_GRAYED }
        end
      rescue StandardError => error
        puts "[TT cleanup retired vector/image CNC] #{error.class}: #{error.message}"
      end
      true
    end

    def cleanup_retired_cnc_profile
      begin
        FileUtils.rm_f(File.join(ROOT, 'cnc_profile_tool.rb'))
        FileUtils.rm_f(File.join(ROOT, 'icons', 'cnc_profile.svg'))

        if const_defined?(:CNCProfileTool, false)
          runtime = const_get(:CNCProfileTool)
          dialog = runtime.instance_variable_get(:@dialog) if runtime.respond_to?(:instance_variable_get)
          dialog.close if dialog && dialog.respond_to?(:close)
          remove_const(:CNCProfileTool)
        end

        if instance_variable_defined?(:@cnc_profile_cmd) && @cnc_profile_cmd
          @cnc_profile_cmd.tooltip = 'Chức năng TẠO TIẾT DIỆN CNC đã gỡ'
          @cnc_profile_cmd.status_bar_text = 'TẠO TIẾT DIỆN CNC đã được xóa khỏi TRẦN TUẤN NỘI THẤT. Mở lại SketchUp để toolbar/menu làm sạch hoàn toàn.'
          @cnc_profile_cmd.set_validation_proc { MF_GRAYED }
        end
      rescue StandardError => error
        puts "[TT cleanup retired CNC profile] #{error.class}: #{error.message}"
      end
      true
    end

    # Gỡ các công cụ đã ngừng phát triển; không đụng đến dữ liệu tem nhãn.
    def cleanup_retired_cnc_ncstudio
      begin
        FileUtils.rm_f(File.join(ROOT, 'gcode_export_tool.rb'))
        FileUtils.rm_f(File.join(ROOT, 'gcode_feature_scan.rb'))
        FileUtils.rm_f(File.join(ROOT, 'icons', 'gcode_export.svg'))
        if const_defined?(:GCodeExport, false)
          runtime = const_get(:GCodeExport)
          dialog = runtime.instance_variable_get(:@dialog) if runtime.respond_to?(:instance_variable_get)
          dialog.close if dialog && dialog.respond_to?(:close)
          remove_const(:GCodeExport)
        end
        if @gcode_export_cmd
          @gcode_export_cmd.tooltip = 'TRẦN TUẤN · CNC NCStudio (ĐÃ GỠ)'
          @gcode_export_cmd.status_bar_text = 'Công cụ CNC NCStudio đã được gỡ khỏi hệ thống.'
          @gcode_export_cmd.set_validation_proc { MF_GRAYED }
        end
      rescue StandardError => error
        puts "[TT cleanup CNC NCStudio] #{error.class}: #{error.message}"
      end
      true
    end

    # Remove obsolete label and edge-banding features from existing installs.
    # The edge_banding.svg icon is retained because TẠO RÃNH LED still uses it.
    def cleanup_removed_label_edge_tools
      begin
        if const_defined?(:LabelTool, false)
          runtime = const_get(:LabelTool)
          dialog = runtime.instance_variable_get(:@dialog) if runtime.respond_to?(:instance_variable_get)
          dialog.close if dialog && dialog.respond_to?(:close)
          remove_const(:LabelTool)
        end
        remove_const(:EdgeBandingTool) if const_defined?(:EdgeBandingTool, false)
        [:@label_tool_cmd, :@edge_banding_cmd].each do |key|
          cmd = instance_variable_get(key)
          next unless cmd
          begin
            @toolbar.remove_item(cmd) if @toolbar && @toolbar.respond_to?(:remove_item)
          rescue StandardError
            nil
          end
          begin
            @main_menu.remove_item(cmd) if @main_menu && @main_menu.respond_to?(:remove_item)
          rescue StandardError
            nil
          end
          remove_instance_variable(key) if instance_variable_defined?(key)
        end
        FileUtils.rm_f(File.join(ROOT, 'label_tool.rb'))
        FileUtils.rm_f(File.join(ROOT, 'edge_banding_tool.rb'))
        FileUtils.rm_f(File.join(ROOT, 'icons', 'label.svg'))
      rescue StandardError => error
        puts "[TT cleanup label/edge tools] #{error.class}: #{error.message}"
        return false
      end
      true
    end

    # Remove the retired LED groove tool from older live SketchUp sessions.
    def cleanup_removed_led_groove
      begin
        if const_defined?(:LedGrooveTool, false)
          runtime = const_get(:LedGrooveTool)
          model = Sketchup.active_model
          if model && model.respond_to?(:tools) && model.tools.respond_to?(:active_tool) &&
             runtime.const_defined?(:Tool, false) &&
             model.tools.active_tool.is_a?(runtime.const_get(:Tool))
            model.select_tool(nil)
          end
          dialog = runtime.instance_variable_get(:@dialog) if runtime.respond_to?(:instance_variable_get)
          dialog.close if dialog && dialog.respond_to?(:close)
          remove_const(:LedGrooveTool)
        end

        [:@led_groove_cmd].each do |key|
          cmd = instance_variable_get(key)
          next unless cmd
          begin
            @toolbar.remove_item(cmd) if @toolbar && @toolbar.respond_to?(:remove_item)
          rescue StandardError
            nil
          end
          begin
            @main_menu.remove_item(cmd) if @main_menu && @main_menu.respond_to?(:remove_item)
          rescue StandardError
            nil
          end
          remove_instance_variable(key) if instance_variable_defined?(key)
        end

        FileUtils.rm_f(File.join(ROOT, 'led_groove_tool.rb'))
        FileUtils.rm_f(File.join(ROOT, 'icons', 'edge_banding.svg'))
      rescue StandardError => error
        puts "[TT cleanup LED groove] #{error.class}: #{error.message}"
        return false
      end
      true
    end

    def retire_removed_tools
      model = Sketchup.active_model
      if model && model.respond_to?(:tools) && model.tools.respond_to?(:active_tool)
        active = model.tools.active_tool
        model.select_tool(nil) if active && ((defined?(ScaleCornerLock::Tool) && active.is_a?(ScaleCornerLock::Tool)) || (defined?(CamChot) && CamChot.const_defined?(:Tool, false) && active.is_a?(CamChot.const_get(:Tool))))
      end
      [:@scale_corner_lock_cmd, :@cam_chot_cmd].each do |key|
        cmd = instance_variable_get(key)
        next unless cmd
        begin; @toolbar.remove_item(cmd) if @toolbar && @toolbar.respond_to?(:remove_item); rescue StandardError; end
        begin; @main_menu.remove_item(cmd) if @main_menu && @main_menu.respond_to?(:remove_item); rescue StandardError; end
        cmd.set_validation_proc { MF_GRAYED } if cmd.respond_to?(:set_validation_proc)
      end
      remove_const(:ScaleCornerLock) if const_defined?(:ScaleCornerLock, false)
      remove_const(:CamChot) if const_defined?(:CamChot, false)
      %w[scale_corner_lock.rb cam_chot_tool.rb icons/scale_corner_lock.svg icons/cam_chot.svg].each { |f| FileUtils.rm_f(File.join(ROOT, f)) }
      true
    rescue StandardError => error
      puts "[TT retire removed tools] #{error.class}: #{error.message}"
      false
    end

    def install_ui
      retire_removed_tools
      cleanup_retired_chatgpt
      cleanup_retired_wine_rack_data
      cleanup_retired_library
      cleanup_retired_cabinet_door
      cleanup_retired_vector_image_cnc
      cleanup_retired_cnc_profile
      cleanup_retired_cnc_ncstudio
      cleanup_removed_label_edge_tools
      cleanup_removed_led_groove
      unless @ui_installed
        @ui_installed = true
        @main_menu = UI.menu('Extensions').add_submenu(NAME)
        @toolbar = UI::Toolbar.new(NAME)
        [
          command('Vẽ Ván', 've_van.svg', 'P1/P2 xác định hướng tại P2; TAB theo Face; SHIFT mép/tâm/mép; nhập độ dày; click tạo', :board) { Board.activate },
          command('Cài Đặt Chung', 'settings.svg', 'Mở cài đặt toàn hệ thống') { Settings.show },
          command('Kiểm Tra Cập Nhật', 'update.svg', 'Kiểm tra và nạp phiên bản mới') { Updater.check(true) }
        ].each do |cmd|
          @main_menu.add_item(cmd)
          @toolbar.add_item(cmd)
        end
      end

      retire_tiet_dien_ui
      install_box_ui
      install_drawer_ui
      install_door_standard_ui
      install_onclick_ui
      install_rename_ui
      install_tam_pro_ui
      install_bao_gia_ui
      install_slat_wall_ui
      install_round_ui
      install_board_check_ui
      install_stretch_mode_ui
      install_grain_ui
      install_material_reset_ui
      install_delete_faces_ui
      install_door_open_mark_ui
      install_notch_ui
      install_wine_rack_ui
      install_cut_block_ui
      install_push_block_fast_ui
      install_path_draw_ui
      install_path_array_ui
      install_tam_day_ui
      install_tag_manager_ui
      install_wall_block_ui
      install_cad_walls_ui
      install_don_dim_line_ui
      install_divide_boards_ui
      install_layout_stats_ui
      install_contact_profile_ui
      install_dimensions_ui
      install_model_export_ui
      install_phao_goc_l_ui
      refresh_feature_commands
      # Không tạo thư viện công cụ riêng; dùng trực tiếp Toolbar icon của SketchUp.
      begin
        @toolbar.remove_item(@gallery_command) if @toolbar && @gallery_command && @toolbar.respond_to?(:remove_item)
      rescue StandardError => toolbar_cleanup_error
        puts "[TT toolbar cleanup] #{toolbar_cleanup_error.class}: #{toolbar_cleanup_error.message}"
      end
      # 1.9.602: gỡ giao diện HTML nổi "THANH CÔNG CỤ".
      # Đóng cửa sổ cũ nếu đang mở và chỉ giữ toolbar native của SketchUp.
      begin
        @floating_toolbar_dialog.close if @floating_toolbar_dialog && @floating_toolbar_dialog.visible?
      rescue StandardError => toolbar_close_error
        puts "[TT close floating toolbar] #{toolbar_close_error.class}: #{toolbar_close_error.message}"
      ensure
        @floating_toolbar_dialog = nil
      end
      @toolbar.show if @toolbar && @toolbar.respond_to?(:show)
      # Kiểm tra phiên bản mới sau khi người dùng chủ động nạp công cụ; không tự cài âm thầm.
      unless @startup_update_check_scheduled
        @startup_update_check_scheduled = true
        UI.start_timer(5.0, false) { Updater.check(false) if setting('auto_update', true) && const_defined?(:Updater, false) }
      end
      # Theo dõi GitHub liên tục trong phiên SketchUp; tự cài và nạp nóng mỗi khi có bản mới.
      unless @auto_update_monitor_started
        @auto_update_monitor_started = true
        UI.start_timer(60.0, true) do
          begin
            Updater.check(false) if setting('auto_update', true) && const_defined?(:Updater, false)
          rescue StandardError, ScriptError => error
            puts "[TT auto update monitor] #{error.class}: #{error.message}"
            log_runtime_diagnostic('AUTO_UPDATE_MONITOR', "#{error.class}: #{error.message}")
          end
        end
      end
      true
    end


    def retire_tiet_dien_ui
      model = Sketchup.active_model
      if model && defined?(TietDienTheoBienDang) && model.tools.active_tool == TietDienTheoBienDang
        model.select_tool(nil)
      end
      if @tiet_dien_cmd
        @tiet_dien_cmd.set_validation_proc { MF_GRAYED }
        @tiet_dien_cmd.tooltip = 'TẠO TIẾT DIỆN THEO BIÊN DẠNG (ĐÃ GỠ)'
        @tiet_dien_cmd.status_bar_text = 'Chức năng đã được gỡ khỏi hệ thống.'
      end
      (@gallery_items ||= {}).delete('TẠO TIẾT DIỆN THEO BIÊN DẠNG')
      remove_const(:TietDienTheoBienDang) if const_defined?(:TietDienTheoBienDang, false)
      FileUtils.rm_f(File.join(ROOT, 'tiet_dien_theo_bien_dang.rb'))
      FileUtils.rm_f(File.join(ROOT, 'icons', 'tiet_dien.svg'))
      true
    rescue StandardError => error
      puts "[TT retire TietDien] #{error.class}: #{error.message}"
      false
    end

    def install_box_ui
      return if @box_ui_installed
      return unless defined?(TranTuanNoiThat::Box)
      @box_ui_installed = true
      cmd = command('Tạo Khối BOX', 'box.svg', 'Tạo BOX khối đặc/khung · SHIFT xoay 90° khi đặt', :box) { Box.show_dialog }
      add_feature_command(cmd)
    end

    def install_drawer_ui
      return if @drawer_ui_installed
      return unless defined?(TranTuanNoiThat::Drawer)
      @drawer_ui_installed = true
      cmd = command('Vẽ Ngăn Kéo', 'drawer.svg', 'Vẽ ngăn kéo 5 tấm theo vùng P1/P2', :drawer) { Drawer.activate }
      add_feature_command(cmd)
    end

    def install_door_standard_ui
      return false unless defined?(TranTuanNoiThat::DoorStandard)

      @cabinet_door_cmd ||= command(
        'Tạo Cánh Chuẩn',
        'door_standard.svg',
        'P1-P2 chéo tự do · chia lồng từng cánh · đường cũ khóa giữ nguyên · SHIFT Dọc/Ngang · CTRL Lọt/Phủ · TAB cài đặt'
      ) { DoorStandard.activate }

      # Đồng bộ lại text/icon khi hot reload từ command Vẽ Cánh Tủ cũ.
      @cabinet_door_cmd.tooltip = 'Tạo Cánh Chuẩn'
      @cabinet_door_cmd.status_bar_text = 'P1-P2 chéo tự do · chia lồng từng cánh · đường cũ khóa giữ nguyên · SHIFT Dọc/Ngang · CTRL Lọt/Phủ · TAB cài đặt.'
      @cabinet_door_cmd.menu_text = 'Tạo Cánh Chuẩn' if @cabinet_door_cmd.respond_to?(:menu_text=)
      icon = File.join(ROOT, 'icons', 'door_standard.svg')
      if File.file?(icon)
        @cabinet_door_cmd.small_icon = icon
        @cabinet_door_cmd.large_icon = icon
      end

      add_feature_command_once(@cabinet_door_cmd, :cabinet_door_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI DoorStandard] #{error.class}: #{error.message}"
      false
    end

    def install_onclick_ui
      return false unless defined?(TranTuanNoiThat::OnClick)
      @onclick_cmd ||= command(
        'ONCLICK - Chuyển Động Liên Kết',
        'onclick.svg',
        'Chọn từ 2 Group/Component trở lên để cài đặt liên kết; sau đó click đối tượng để mở/đóng đồng bộ'
      ) { OnClick.activate }
      add_feature_command_once(@onclick_cmd, :onclick_menu_installed)
      @onclick_settings_cmd ||= command(
        'Cài Đặt ONCLICK - Liên Kết',
        'onclick.svg',
        'Chọn ít nhất 2 Group/Component rồi thiết lập chuyển động riêng cho từng đối tượng'
      ) { OnClick.configure }
      add_feature_command_once(@onclick_settings_cmd, :onclick_settings_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI ONCLICK] #{error.class}: #{error.message}"
      false
    end

    def install_rename_ui
      return false unless defined?(TranTuanNoiThat::RenameTool)

      # Nút cũ trước 1.9.260 đang trỏ RenameTool.show nhưng mang tên THỐNG KÊ VÁN.
      # Giữ chính command đó và đổi đúng thành ĐỔI TÊN để hot-reload không tạo nút chết.
      @rename_cmd ||= command(
        'ĐỔI TÊN',
        'tam_rename.svg',
        'Đổi tên Group/Component và Tag/Layer · chọn một hoặc nhiều đối tượng'
      ) { RenameTool.show }

      @rename_cmd.tooltip = 'ĐỔI TÊN'
      @rename_cmd.status_bar_text = 'Đổi tên Group/Component và Tag/Layer · hỗ trợ chọn nhiều đối tượng.'
      @rename_cmd.menu_text = 'ĐỔI TÊN' if @rename_cmd.respond_to?(:menu_text=)
      rename_icon = File.join(ROOT, 'icons', 'tam_rename.svg')
      if File.file?(rename_icon)
        @rename_cmd.small_icon = rename_icon
        @rename_cmd.large_icon = rename_icon
      end
      add_feature_command_once(@rename_cmd, :rename_menu_installed)

      @board_stats_cmd ||= command(
        'THỐNG KÊ VÁN',
        'board_stats.svg',
        'Quét ván · Dài/Rộng/Dày · số lượng · diện tích · tìm tấm'
      ) { BoardStatsTool.show }

      @board_stats_cmd.tooltip = 'THỐNG KÊ VÁN'
      @board_stats_cmd.status_bar_text = 'Quét ván · Dài/Rộng/Dày · số lượng · diện tích · tìm tấm.'
      @board_stats_cmd.menu_text = 'THỐNG KÊ VÁN' if @board_stats_cmd.respond_to?(:menu_text=)
      stats_icon = File.join(ROOT, 'icons', 'board_stats.svg')
      if File.file?(stats_icon)
        @board_stats_cmd.small_icon = stats_icon
        @board_stats_cmd.large_icon = stats_icon
      end
      add_feature_command_once(@board_stats_cmd, :board_stats_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI Rename/BoardStats] #{error.class}: #{error.message}"
      false
    end

    def install_tam_pro_ui
      return false unless defined?(TranTuanNoiThat::TamPro)
      # Gọi commands một lần để vô hiệu nút Đổi Tên cũ của TamPro khi hot-reload.
      TamPro.commands if TamPro.respond_to?(:commands)
      TamPro.add_menu_items(@main_menu)
      TamPro.add_toolbar_items(@toolbar)
      true
    rescue StandardError => error
      puts "[TT UI TamPro] #{error.class}: #{error.message}"
      false
    end

    def install_bao_gia_ui
      return false unless defined?(TranTuanNoiThat::BaoGiaTool)
      @bao_gia_cmd ||= command(
        'Bảng Báo Giá',
        'bao_gia.svg',
        'Lập báo giá · Lưu/Mở · QR VietQR · Xuất PDF · Chia sẻ Zalo'
      ) { BaoGiaTool.show }
      add_feature_command_once(@bao_gia_cmd, :bao_gia_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI BaoGia] #{error.class}: #{error.message}"
      false
    end

    def install_slat_wall_ui
      return false unless defined?(TranTuanNoiThat::SlatWall)
      @slat_wall_cmd ||= command('Tạo Vách Lam', 'slat_wall.svg',
        'Bắt Face hoặc hai góc · Preview lam · TAB thông số · SHIFT đổi hướng') { SlatWall.activate }
      @slat_wall_cmd.status_bar_text = 'Bắt Face hoặc hai góc · Preview lam · TAB thông số · SHIFT đổi hướng'
      add_feature_command_once(@slat_wall_cmd, :slat_wall_menu_installed)
      true
    end

    def install_round_ui
      return false unless defined?(TranTuanNoiThat::Round)
      @round_ui_installed = true
      @round_cmd ||= command('Bo Cong Khối', 'bo_cong.svg', 'Bo cung lồi/lõm; giữ 2 biên đầu/cuối', :round) { Round.activate }
      add_feature_command_once(@round_cmd, :round_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI Round] #{error.class}: #{error.message}"
      false
    end

    def install_board_check_ui
      return false unless defined?(TranTuanNoiThat::BoardCheckTool)
      @board_check_cmd ||= command('KIỂM TRA TẤM', 'board_check.svg', 'Rê chuột qua từng tấm để xem ngang × rộng × dày và instance.') { BoardCheckTool.activate }
      @board_check_cmd.tooltip = 'KIỂM TRA TẤM'
      @board_check_cmd.menu_text = 'KIỂM TRA TẤM' if @board_check_cmd.respond_to?(:menu_text=)
      @board_check_cmd.status_bar_text = 'Rê chuột lên tấm: tự nhận diện instance và hiển thị ngang, rộng, dày (mm). ESC để thoát.'
      add_feature_command_once(@board_check_cmd, :board_check_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI BoardCheck] #{error.class}: #{error.message}"
      false
    end

    def install_stretch_mode_ui
      return false unless defined?(TranTuanNoiThat::StretchMode)
      @stretch_mode_ui_installed = true
      @stretch_mode_cmd ||= command('Co Giãn Khối MODE', 'stretch_mode.svg', 'AUTO QUÉT co/kéo khối; TAB đổi sang 3 ĐIỂM.', :stretch_mode) { StretchMode.activate }
      add_feature_command_once(@stretch_mode_cmd, :stretch_mode_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI StretchMode] #{error.class}: #{error.message}"
      false
    end

    def install_divide_boards_ui
      return false unless defined?(TranTuanNoiThat::DivideBoards)
      @divide_boards_cmd ||= command('Chia ván lọt lòng', 'divide_boards.svg', 'Chọn Face tấm mẫu; kéo hướng; /N chia đều khe; TAB mép/tâm/mép; click hoặc ENTER tạo.') { DivideBoards.activate }
      add_feature_command_once(@divide_boards_cmd, :divide_boards_menu_installed)
    end

    def install_don_dim_line_ui
      @don_dim_line_cmd ||= command('Dọn DIM / Line thừa', 'don_dim_line.svg', 'Dọn DIM trong Group/Component; tùy chọn nét rời; giữ cạnh tạo Face; một lần Undo.') { DonDimLine.run }
      add_feature_command_once(@don_dim_line_cmd, :don_dim_line_menu_installed)
    end

    def install_cad_walls_ui
      @cad_walls_cmd ||= command('Nhập CAD — Dựng tường', 'cad_walls.svg', 'Nhập DWG/DXF hoặc quét CAD đã chọn; lọc lớp, nhận diện nét tường, preview 3D rồi tạo khối.') { CadWalls.open }
      add_feature_command_once(@cad_walls_cmd, :cad_walls_menu_installed)
    end


    def install_wall_block_ui
      @wall_block_cmd ||= command('Vẽ Tường Khối', 'wall_block.svg', 'Nhập dày/cao; chọn P1, P2; TAB đổi giữa/trái/phải; vẽ nối tiếp.') { VeTuongKhoi.start_tool }
      @merge_groups_cmd ||= command('Gộp Group thành 1 khối', 'merge_groups.svg', 'Chọn từ 2 Group; ưu tiên hợp nhất Solid, nếu không được thì gom thành một Group.') { VeTuongKhoi.merge_selected_groups }
      add_feature_command_once(@wall_block_cmd, :wall_block_menu_installed)
      add_feature_command_once(@merge_groups_cmd, :merge_groups_menu_installed)
    end

    def install_wine_rack_ui
      return false unless defined?(TranTuanNoiThat::WineRack)

      @wine_rack_cmd ||= command(
        'KHẤU ÂM DƯƠNG',
        'khau_am_duong.svg',
        'Chọn/quét chọn nhiều Solid trước khi chạy lệnh hoặc CTRL+CLICK thêm/bớt · tự tìm các cặp giao nhau · khấu hàng loạt trong 1 Undo'
      ) { WineRack.activate }

      # Hot reload: đổi ngay tên/icon của command Vẽ Ô Rượu cũ.
      @wine_rack_cmd.tooltip = 'KHẤU ÂM DƯƠNG'
      @wine_rack_cmd.status_bar_text = 'Hỗ trợ chọn/quét chọn nhiều Group/Component Solid. 3+ tấm: tự tìm các cặp giao 3D và khấu hàng loạt trong 1 Undo. CTRL+CLICK thêm/bớt · TAB cài đặt · SHIFT đảo A/B.'
      @wine_rack_cmd.menu_text = 'KHẤU ÂM DƯƠNG' if @wine_rack_cmd.respond_to?(:menu_text=)

      icon = File.join(ROOT, 'icons', 'khau_am_duong.svg')
      if File.file?(icon)
        @wine_rack_cmd.small_icon = icon
        @wine_rack_cmd.large_icon = icon
      end

      add_feature_command_once(@wine_rack_cmd, :wine_rack_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI KhauAmDuong] #{error.class}: #{error.message}"
      false
    end

    def install_cut_block_ui
      return false unless defined?(TranTuanNoiThat::CutBlock)
      @cut_block_cmd ||= command('Cắt Khối', 'cut_block.svg', 'Quét chọn khối · preview mặt cắt · CLICK cắt ngay, giữ cả hai phần · mũi tên/TAB đổi trục') { CutBlock.activate }
      @cut_block_cmd.status_bar_text = 'Quét chọn khối · preview mặt cắt · CLICK cắt ngay, giữ cả hai phần · mũi tên/TAB đổi trục'
      add_feature_command_once(@cut_block_cmd, :cut_block_menu_installed)
    end

    def install_tag_manager_ui
      return false unless defined?(TranTuanNoiThat::TagManager)
      @tag_manager_cmd ||= command(
        'GẮN TAGS',
        'tag_manager.svg',
        'Chọn Group/Component · tạo Tag · gắn Tag hàng loạt · hỗ trợ cấu kiện lồng nhau'
      ) { TagManager.show }
      add_feature_command_once(@tag_manager_cmd, :tag_manager_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI TagManager] #{error.class}: #{error.message}"
      false
    end


    def cleanup_retired_push_block_fast
      begin
        FileUtils.rm_f(File.join(ROOT, 'push_block_fast_tool.rb'))
        FileUtils.rm_f(File.join(ROOT, 'icons', 'push_block_fast.svg'))
        if @push_block_fast_cmd
          @push_block_fast_cmd.tooltip = 'KÉO MẶT FACE (ĐÃ GỠ)'
          @push_block_fast_cmd.status_bar_text = 'Chức năng KÉO MẶT FACE đã được gỡ khỏi hệ thống.'
          @push_block_fast_cmd.set_validation_proc { MF_GRAYED }
        end
        if const_defined?(:PushBlockFast, false)
          send(:remove_const, :PushBlockFast)
        end
      rescue StandardError => error
        puts "[TT cleanup Kéo mặt Face] #{error.class}: #{error.message}"
      end
      true
    end

    def install_push_block_fast_ui
      return false unless defined?(TranTuanNoiThat::PushBlockFast)
      @push_block_fast_cmd ||= command('PUSH', 'push.svg', 'Rê vào mặt trong Group/Component · click chọn mặt · kéo chuột chọn hướng · nhập khoảng cách · Enter thực hiện') { PushBlockFast.activate }
      @push_block_fast_cmd.status_bar_text = 'PUSH: click mặt · kéo chọn hướng · nhập khoảng cách · Enter thực hiện · ESC hủy'
      add_feature_command_once(@push_block_fast_cmd, :push_block_fast_menu_installed)
    end

    def install_notch_ui
      return false unless defined?(TranTuanNoiThat::NotchTool)
      @notch_cmd ||= command('Khấu ván AUTO', 'notch.svg', 'Click khấu ngay; SHIFT đổi khuôn/tấm bị khấu; TAB lưu mở rộng biên và dao; hoàn tất chỉ beep.') { NotchTool.activate }
      add_feature_command_once(@notch_cmd, :notch_menu_installed)
    end

    def install_material_reset_ui
      return false unless defined?(TranTuanNoiThat::MaterialReset)

      @material_reset_cmd ||= command(
        'Xóa Vật Liệu → Mặc Định',
        'reset_material.svg',
        'Chọn Face / Group / Component → xóa Material mặt trước, mặt sau và bên trong → trả về Default Material · 1 Undo.'
      ) { MaterialReset.run }

      @material_reset_cmd.tooltip = 'Xóa Vật Liệu → Mặc Định'
      @material_reset_cmd.status_bar_text = 'Chọn 1 hoặc nhiều Face/Group/Component rồi bấm: xóa vật liệu về mặc định, giữ nguyên hình học/Tag/Group.'
      @material_reset_cmd.menu_text = 'Xóa Vật Liệu → Mặc Định' if @material_reset_cmd.respond_to?(:menu_text=)

      add_feature_command_once(
        @material_reset_cmd,
        :material_reset_menu_installed
      )
      true
    rescue StandardError => error
      puts "[TT UI MaterialReset] #{error.class}: #{error.message}"
      false
    end

    def install_delete_faces_ui
      return false unless defined?(TranTuanNoiThat::DeleteFacesTool)

      @delete_faces_cmd ||= command(
        'XÓA FACE → GIỮ KHUNG',
        'delete_faces.svg',
        'Chọn/quét Face / Group / Component → xóa Face ngay → tự đóng thành GROUP KHUNG · phím tắt đề xuất: X · 1 Undo.'
      ) { DeleteFacesTool.run }

      @delete_faces_cmd.tooltip = 'XÓA FACE → GIỮ KHUNG'
      @delete_faces_cmd.status_bar_text = 'Chọn/quét đối tượng → xóa Face ngay → mỗi đối tượng thành 1 GROUP KHUNG. Phím tắt đề xuất: X.'
      @delete_faces_cmd.menu_text = 'XÓA FACE → GIỮ KHUNG' if @delete_faces_cmd.respond_to?(:menu_text=)

      add_feature_command_once(
        @delete_faces_cmd,
        :delete_faces_menu_installed
      )

      # SketchUp 2022 đôi khi không index tốt menu Unicode/submenu vào Preferences > Shortcuts.
      # Tạo một alias ASCII ở menu Extensions cấp ngoài để luôn tìm thấy.
      @delete_faces_shortcut_cmd ||= UI::Command.new(
        'TT - Xoa Face Giu Khung'
      ) { DeleteFacesTool.run }

      icon = File.join(ROOT, 'icons', 'delete_faces.svg')
      @delete_faces_shortcut_cmd.small_icon = icon
      @delete_faces_shortcut_cmd.large_icon = icon
      @delete_faces_shortcut_cmd.tooltip = 'TT - Xoa Face Giu Khung'
      @delete_faces_shortcut_cmd.status_bar_text = 'Shortcut alias cho XÓA FACE → GIỮ KHUNG. Gán phím X trong Preferences > Shortcuts.'

      unless @delete_faces_shortcut_menu_installed
        UI.menu('Extensions').add_item(@delete_faces_shortcut_cmd)
        @delete_faces_shortcut_menu_installed = true
      end

      true
    rescue StandardError => error
      puts "[TT UI DeleteFaces] #{error.class}: #{error.message}"
      false
    end

    def install_door_open_mark_ui
      return false unless defined?(TranTuanNoiThat::DoorOpenMark)
      @door_open_mark_cmd ||= command('Đánh dấu hướng mở cánh', 'door_open_mark.svg', 'Giữa tấm: X nét đứt. Gần cạnh: V đỉnh phía bản lề. Click tạo dấu.') { DoorOpenMark.activate }
      add_feature_command_once(@door_open_mark_cmd, :door_open_mark_menu_installed)
    end

    def install_grain_ui
      return false unless defined?(TranTuanNoiThat::Grain)
      @grain_ui_installed = true
      @grain_cmd ||= command(
        'Xoay Vân Ván',
        'grain.svg',
        'Preview quét trước khi áp dụng · rule chi tiết · khổ theo vật liệu · UV đúng tỷ lệ · nạp nóng an toàn.',
        :grain
      ) { Grain.activate }
      @grain_cmd.status_bar_text = 'Theo chiều dài từng tấm · UV 1220×2440 mm · TAB Tự động/Thủ công · A quét · ENTER áp dụng'
      add_feature_command_once(@grain_cmd, :grain_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI Grain] #{error.class}: #{error.message}"
      false
    end



    def install_gcode_export_ui
      return false unless defined?(TranTuanNoiThat::GCodeExport)
      @gcode_export_cmd ||= command(
        'Xuất G-code NCStudio',
        'gcode_export.svg',
        'Quét Group/Component đã chọn · dao Ø6 mm mặc định · xem thông tin và xuất .NC'
      ) { GCodeExport.run }
      add_feature_command_once(@gcode_export_cmd, :gcode_export_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI G-code] #{error.class}: #{error.message}"
      false
    end

    def install_phao_goc_l_ui
      return false unless defined?(TranTuanNoiThat::PhaoGocL)
      @phao_goc_l_cmd ||= command(
        'TẠO PHÀO GÓC L',
        'phao_goc_l.svg',
        'Dựng phào góc L/U/khép kín · nhập A, B, T, độ nhô và vị trí chân đế · từng thanh là Group riêng'
      ) { PhaoGocL.run }
      add_feature_command_once(@phao_goc_l_cmd, :phao_goc_l_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI PhaoGocL] #{error.class}: #{error.message}"
      false
    end


    def install_model_export_ui
      # Vô hiệu hóa nút Thư viện vật liệu cũ còn tồn tại trong phiên SketchUp đang mở.
      @material_catalog_cmd.set_validation_proc { MF_GRAYED } if @material_catalog_cmd
      return false unless defined?(TranTuanNoiThat::ModelExport)
      @model_export_cmd ||= command(
        'XUẤT BẢN VẼ LẮP ĐẶT',
        'model_export.svg',
        'Quét Group/Component, đồng bộ model lên Web và tạo QR riêng cho từng đối tượng'
      ) { ModelExport.show }
      # Đồng bộ cả command đã tồn tại trong phiên SketchUp khi nạp nóng.
      @model_export_cmd.tooltip = 'XUẤT BẢN VẼ LẮP ĐẶT'
      @model_export_cmd.menu_text = 'XUẤT BẢN VẼ LẮP ĐẶT' if @model_export_cmd.respond_to?(:menu_text=)
      @model_export_cmd.status_bar_text = 'Quét Group/Component, đồng bộ model lên Web và tạo QR riêng cho từng đối tượng.'
      icon = File.join(ROOT, 'icons', 'model_export.svg')
      if File.file?(icon)
        @model_export_cmd.small_icon = icon
        @model_export_cmd.large_icon = icon
      end
      add_feature_command_once(@model_export_cmd, :model_export_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI ModelExport] #{error.class}: #{error.message}"
      false
    end

    def install_path_draw_ui
      return false unless defined?(TranTuanNoiThat::PathDraw)
      @path_draw_cmd ||= command(
        'VẼ ĐƯỜNG DẪN',
        'path_draw.svg',
        'Click liên tiếp tạo đường dẫn · TAB bật/tắt điểm làm mềm · ENTER hoàn tất · ESC hủy'
      ) { PathDraw.activate }
      add_feature_command_once(@path_draw_cmd, :path_draw_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI PathDraw] #{error.class}: #{error.message}"
      false
    end

    def install_tam_day_ui
      return false unless defined?(TranTuanNoiThat::TamDay)
      @tam_day_cmd ||= command(
        'TẠO ĐÁY RÃNH LÙA & XÀ CHÂN',
        've_van.svg',
        'Nhập thông số · click 3 điểm · preview 3D · tạo đáy, đường rãnh và xà chân'
      ) { TamDay.run }
      add_feature_command_once(@tam_day_cmd, :tam_day_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI TamDay] #{error.class}: #{error.message}"
      false
    end

    def install_path_array_ui
      return false unless defined?(TranTuanNoiThat::PathArray)
      @path_array_cmd ||= command(
        'RẢI ĐỐI TƯỢNG THEO ĐƯỜNG DẪN',
        'path_array.svg',
        'Chọn Group/Component mẫu · click đường dẫn · rê trái/phải chỉnh số lượng · TAB chốt · SHIFT bắt điểm · nhập khoảng cách · ENTER tạo'
      ) { PathArray.activate }
      add_feature_command_once(@path_array_cmd, :path_array_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI PathArray] #{error.class}: #{error.message}"
      false
    end

    def install_dimensions_ui
      # Existing sessions cannot remove toolbar/menu entries through SketchUp's API.
      # Disable the retired command until the next SketchUp restart.
      @dim_points_cmd.set_validation_proc { MF_GRAYED } if @dim_points_cmd
      @dim_auto_cmd ||= command('DIM 2 điểm', 'dim_auto.svg', 'Mặc định DIM 2 điểm · TAB chuyển DIM đa điểm · ENTER tạo chuỗi DIM đa điểm.') { DetailDimensions.launch }
      @dim_auto_cmd.tooltip = 'DIM 2 điểm'
      @dim_auto_cmd.status_bar_text = 'DIM 2 điểm: di chuột tự nhận X/Y/Z theo Model Axis · bỏ guide phụ · tự bỏ qua vector 0 · TAB đổi DIM đa điểm.'
      add_feature_command_once(@dim_auto_cmd, :dim_auto_menu_installed)
    end

    def install_layout_stats_ui
      return false unless defined?(TranTuanNoiThat::LayoutStats)
      @layout_stats_ui_installed = true
      @layout_stats_cmd ||= command(
        'Xuất Layout',
        'layout_stats.svg',
        'Xuất LayOut/PDF kỹ thuật. Thống kê ván dùng lệnh riêng.',
        :layout_stats
      ) { LayoutStats.show }
      add_feature_command_once(@layout_stats_cmd, :layout_stats_menu_installed)
      true
    rescue StandardError => error
      puts "[TT UI LayoutStats] #{error.class}: #{error.message}"
      false
    end


    def add_feature_command(cmd)
      (@main_menu || UI.menu('Extensions')).add_item(cmd)
      @toolbar.add_item(cmd) if @toolbar && !toolbar_has_command?(@toolbar, cmd.tooltip)
      @toolbar.show if @toolbar
    end

    def add_feature_command_once(cmd, menu_flag)
      unless instance_variable_get("@#{menu_flag}")
        (@main_menu || UI.menu('Extensions')).add_item(cmd)
        instance_variable_set("@#{menu_flag}", true)
      end
      if @toolbar && !toolbar_has_command?(@toolbar, cmd.tooltip)
        @toolbar.add_item(cmd)
      end
      @toolbar.show if @toolbar
    end

    def toolbar_has_command?(toolbar, tooltip)
      return false unless toolbar
      @toolbar.each do |item|
        next unless item.is_a?(UI::Command)
        return true if item.tooltip.to_s == tooltip.to_s
      end
      false
    rescue StandardError
      false
    end

    # 1.9.591: Thanh công cụ tự chia cột, co giãn icon/chữ theo kích thước cửa sổ.
    # Thanh công cụ nổi: icon phía trên, tên chức năng bên dưới.
    # Các nút gọi trực tiếp block Ruby đã đăng ký trong command(), không tạo lại chức năng.
    def show_floating_toolbar
      @gallery_items ||= {}
      dialog = @floating_toolbar_dialog
      if dialog && dialog.visible?
        dialog.bring_to_front
        return true
      end

      dialog = UI::HtmlDialog.new(
        dialog_title: 'TRẦN TUẤN NỘI THẤT – THANH CÔNG CỤ',
        preferences_key: 'TranTuanNoiThat_FloatingToolbar',
        scrollable: false, resizable: true, width: 1180, height: 190,
        style: UI::HtmlDialog::STYLE_UTILITY
      )
      @floating_toolbar_dialog = dialog
      dialog.add_action_callback('run_tool') do |_context, title|
        tool_title = title.to_s
        item = (@gallery_items || {})[tool_title]
        unless item && item[:action]
          log_runtime_diagnostic('FLOATING_TOOLBAR_MISSING_COMMAND', tool_title)
          UI.messagebox("Không tìm thấy lệnh cho nút: #{tool_title}")
          next
        end

        # Chuyển lệnh ra khỏi callback HtmlDialog để SketchUp xử lý an toàn
        # các thao tác UI / Tool.activate / HtmlDialog từ vòng lặp giao diện.
        UI.start_timer(0, false) do
          begin
            log_runtime_diagnostic('FLOATING_TOOLBAR_CLICK', tool_title)
            item[:action].call
          rescue StandardError, ScriptError => error
            log_runtime_diagnostic('FLOATING_TOOLBAR_COMMAND', "#{tool_title}: #{error.class}: #{error.message}")
            UI.messagebox("Không chạy được chức năng #{tool_title}:\\n#{error.class}: #{error.message}")
          end
        end
      end

      cards = (@gallery_items || {}).sort_by { |title, _item| title.downcase }.map do |title, item|
        icon_html = if File.file?(item[:icon].to_s)
          encoded = Base64.strict_encode64(File.binread(item[:icon].to_s))
          mime = File.extname(item[:icon].to_s).downcase == '.png' ? 'image/png' : 'image/svg+xml'
          %(<img class="tool-icon" src="data:#{mime};base64,#{encoded}" alt="">)
        else
          %(<span class="missing-icon">TT</span>)
        end
        %(<button type="button" class="tool" data-title="#{CGI.escapeHTML(title)}" title="#{CGI.escapeHTML(item[:description].to_s)}">#{icon_html}<span>#{CGI.escapeHTML(title)}</span></button>)
      end.join

      html = <<~HTML
        <!doctype html><html lang="vi"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>
        *{box-sizing:border-box}html,body{margin:0;width:100%;height:100%;overflow:hidden}
        body{font:12px 'Segoe UI',Arial,sans-serif;color:#203246;background:#edf2f7;border:1px solid #c8d3df}
        header{height:25px;padding:4px 10px;background:#203b55;color:#fff;font-weight:700;letter-spacing:.3px}
        .tools{height:calc(100% - 25px);display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,72px),1fr));grid-auto-rows:minmax(76px,auto);align-content:start;gap:4px;padding:6px 8px;overflow-x:hidden;overflow-y:auto}
        .tool{width:100%;min-width:0;min-height:72px;border:1px solid transparent;border-radius:6px;background:transparent;color:#203246;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:3px;padding:4px 2px;cursor:pointer}
        .tool:hover{background:#fff;border-color:#b9c9d8;box-shadow:0 1px 3px #20324622}
        .tool-icon,.missing-icon{width:clamp(24px,3vw,38px);height:clamp(24px,3vw,38px);object-fit:contain;display:block;flex:0 0 auto}
        .missing-icon{border-radius:7px;background:#dce7f1;display:grid;place-items:center;font-weight:800;color:#1d496b}
        .tool span:last-child{font-size:clamp(8px,.8vw,10px);line-height:1.15;text-align:center;white-space:normal;overflow-wrap:anywhere;max-width:100%;font-weight:600}
        .tools::-webkit-scrollbar{width:6px}.tools::-webkit-scrollbar-thumb{background:#aabaca;border-radius:8px}
        @media(max-width:520px){header{font-size:10px;padding-left:7px}.tools{grid-template-columns:repeat(auto-fit,minmax(62px,1fr));gap:2px;padding:4px}.tool{min-height:64px}}
        </style></head><body><header>TRẦN TUẤN NỘI THẤT · THANH CÔNG CỤ</header>
        <main class="tools">#{cards}</main>
        <script>
        (function(){
          function dispatchTool(button){
            var title = button.getAttribute('data-title') || '';
            if (!title) return;
            button.disabled = true;
            button.classList.add('busy');
            try {
              if (window.sketchup && typeof window.sketchup.run_tool === 'function') {
                window.sketchup.run_tool(title);
              } else {
                button.disabled = false;
                button.classList.remove('busy');
                button.title = 'Không kết nối được SketchUp. Hãy đóng và mở lại thanh công cụ.';
              }
            } catch (error) {
              button.disabled = false;
              button.classList.remove('busy');
              button.title = 'Lỗi gửi lệnh: ' + error.message;
            }
          }
          document.addEventListener('DOMContentLoaded', function(){
            document.querySelectorAll('button.tool[data-title]').forEach(function(button){
              button.addEventListener('click', function(){ dispatchTool(button); });
            });
          });
        })();
        </script>
        </body></html>
      HTML
      dialog.set_html(html)
      dialog.set_on_closed { @floating_toolbar_dialog = nil if @floating_toolbar_dialog == dialog }
      dialog.show
      true
    rescue StandardError, ScriptError => error
      log_runtime_diagnostic('FLOATING_TOOLBAR_UI', "#{error.class}: #{error.message}")
      puts "[TT floating toolbar] #{error.class}: #{error.message}"
      false
    end

    def command(title, icon_name, description, feature = nil, &block)
      cmd = UI::Command.new(title) { block.call }
      icon = File.join(ROOT, 'icons', icon_name)
      cmd.small_icon = icon
      cmd.large_icon = icon
      cmd.tooltip = title
      cmd.status_bar_text = description
      (@gallery_items ||= {})[title.to_s] = { icon: icon, description: description.to_s, action: block }

      # Tham số feature chỉ giữ để tương thích chữ ký method cũ.
      # Không còn khóa command theo Cài Đặt Chung.
      cmd.set_validation_proc { MF_ENABLED } if feature
      cmd
    end


    def gallery_category(title)
      name = title.to_s.downcase
      return 'Thiết kế & tạo hình' if name.match?(/vẽ|box|cánh|cửa|ngăn kéo|bản lề|liên kết|bo cong|chia|khối|vách|tường|rượu/)
      return 'Đo đạc & kiểm tra' if name.match?(/đo|kiểm tra|thống kê|tìm tấm|độ dày|kích thước/)
      return 'Vật liệu & hoàn thiện' if name.match?(/vân|màu|texture|tag/)
      return 'Bản vẽ & xuất file' if name.match?(/layout|xuất|pdf|model|báo giá|g-code|cnc/)
      return 'Quản lý & hệ thống' if name.match?(/cài đặt|cập nhật|đổi tên|quản lý|xóa face/)
      'Công cụ khác'
    end

    def show_tool_gallery
      @gallery_items ||= {}
      dialog = @gallery_dialog
      if dialog && dialog.visible?
        dialog.bring_to_front
        return true
      end
      dialog = UI::HtmlDialog.new(
        dialog_title: 'TRẦN TUẤN NỘI THẤT – THƯ VIỆN CÔNG CỤ',
        preferences_key: 'TranTuanNoiThat_ToolGallery',
        scrollable: true, resizable: true, width: 1240, height: 360,
        style: UI::HtmlDialog::STYLE_DIALOG
      )
      @gallery_dialog = dialog
      dialog.add_action_callback('run_tool') do |_context, title|
        item = (@gallery_items || {})[title.to_s]
        begin
          item[:action].call if item && item[:action]
        rescue StandardError, ScriptError => error
          log_runtime_diagnostic('GALLERY_COMMAND', "#{title}: #{error.class}: #{error.message}")
          UI.messagebox("Không chạy được chức năng #{title}:\\n#{error.class}: #{error.message}")
        end
      end
      groups = (@gallery_items || {}).sort_by { |title, _item| title.downcase }.group_by { |title, _item| gallery_category(title) }
      sections = groups.map do |category, items|
        cards = items.map do |title, item|
          icon_html = if File.file?(item[:icon].to_s)
            encoded = Base64.strict_encode64(File.binread(item[:icon].to_s))
            %(<img class="tool-icon" src="data:image/svg+xml;base64,#{encoded}" alt="">)
          else
            %(<div class="missing-icon">TT</div>)
          end
          %(<button class="tool-card" data-title="#{CGI.escapeHTML(title)}" onclick="runTool(#{title.to_json})">#{icon_html}<span>#{CGI.escapeHTML(title)}</span></button>)
        end.join
        %(<section class="shelf"><h2>#{CGI.escapeHTML(category)}</h2><div class="shelf-track">#{cards}</div></section>)
      end.join
      html = <<~HTML
        <!doctype html><html lang="vi"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <style>
        *{box-sizing:border-box}body{margin:0;padding:14px 16px 18px;background:#f1f2f4;color:#25282d;font:14px "Segoe UI",Arial,sans-serif}
        header{display:flex;align-items:center;justify-content:space-between;gap:12px;margin-bottom:12px}
        h1{font-size:17px;margin:0;font-weight:650}.hint{color:#69717c;font-size:12px}
        .head-tools{display:flex;align-items:center;gap:8px}.view-toggle{border:1px solid #cbd2da;background:#fff;border-radius:7px;padding:7px 11px;color:#26313b;font-weight:600;cursor:pointer}
        .view-toggle.active{background:#263b50;color:#fff;border-color:#263b50}
        .shelf{margin:0 0 14px}.shelf h2{font-size:12px;font-weight:650;margin:0 0 10px;color:#343a40}
        .shelf-track{display:flex;gap:8px;overflow-x:auto;padding:3px 2px 10px;scrollbar-width:thin;scroll-snap-type:x proximity}
        .tool-card{flex:0 0 96px;min-height:96px;border:1px solid #d7dbe0;border-radius:7px;background:#fff;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:6px;padding:8px 6px;cursor:pointer;color:#25282d;scroll-snap-align:start}
        .tool-card:hover{border-color:#8c9aaa;background:#f9fbfd}.tool-icon{width:36px;height:36px;object-fit:contain}.tool-card span{font-size:11px;line-height:1.3;text-align:center;font-weight:600}
        .missing-icon{width:36px;height:36px;display:grid;place-items:center;background:#e8ebef;border-radius:6px;font-weight:700}
        .shelf-track::-webkit-scrollbar{height:6px}.shelf-track::-webkit-scrollbar-thumb{background:#c2c8cf;border-radius:8px}.shelf-track::-webkit-scrollbar-track{background:#e5e8ec}
        body.list-view .shelf-track{display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));overflow:visible}
        body.list-view .tool-card{min-height:48px;flex:initial;flex-direction:row;justify-content:flex-start;text-align:left;padding:6px 10px}
        body.list-view .tool-icon,body.list-view .missing-icon{width:28px;height:28px;flex:0 0 28px}
        body.list-view .tool-card span{text-align:left;font-size:12px}
        @media(max-width:700px){header{align-items:flex-start;flex-direction:column}.hint{display:none}}
        </style></head><body>
        <header><h1>TRẦN TUẤN NỘI THẤT</h1><div class="head-tools"><div class="hint">Gian hàng công cụ · trượt ngang để xem thêm</div><button id="iconMode" class="view-toggle active" onclick="setView('icon')">▦ ICON</button><button id="listMode" class="view-toggle" onclick="setView('list')">☷ DANH SÁCH</button></div></header>
        #{sections}
        <script>
        function runTool(title){if(window.sketchup&&window.sketchup.run_tool){window.sketchup.run_tool(title);}}
        function setView(mode){document.body.classList.toggle('list-view',mode==='list');document.getElementById('iconMode').classList.toggle('active',mode==='icon');document.getElementById('listMode').classList.toggle('active',mode==='list');}
        document.querySelectorAll('.shelf-track').forEach(function(track){track.addEventListener('wheel',function(e){if(Math.abs(e.deltaY)>Math.abs(e.deltaX)){track.scrollLeft+=e.deltaY;e.preventDefault();}},{passive:false});});
        </script></body></html>
      HTML
      dialog.set_html(html)
      dialog.set_on_closed { @gallery_dialog = nil if @gallery_dialog == dialog }
      dialog.show
      true
    rescue StandardError, ScriptError => error
      log_runtime_diagnostic('GALLERY_UI', "#{error.class}: #{error.message}")
      puts "[TT gallery] #{error.class}: #{error.message}"
      false
    end

    def install_gallery_command
      @gallery_command ||= UI::Command.new('Thư viện công cụ dạng gian hàng') { show_tool_gallery }
      icon = File.join(ROOT, 'icons', 'main.svg')
      if File.file?(icon)
        @gallery_command.small_icon = icon
        @gallery_command.large_icon = icon
      end
      @gallery_command.tooltip = 'Mở thư viện công cụ – các gian hàng trượt ngang'
      @gallery_command.status_bar_text = 'Chọn công cụ theo nhóm, kéo ngang để xem thêm'
      unless @gallery_menu_installed
        (@main_menu || UI.menu('Extensions')).add_item(@gallery_command)
        @gallery_menu_installed = true
      end
      @toolbar.add_item(@gallery_command) if @toolbar && !toolbar_has_command?(@toolbar, @gallery_command.tooltip)
      true
    rescue StandardError => error
      puts "[TT gallery command] #{error.class}: #{error.message}"
      false
    end

    # 1.9.502: Compact horizontal gallery cards (96px) with 36px icons; legacy commands preserved.
    # Manifest checksum prepared before this source commit.
    # 1.9.498: Khởi động tối giản, không tạo Toolbar/HtmlDialog khi SketchUp vừa mở.
    # Chỉ thêm một lệnh trong menu Extensions; nạp module khi người dùng chủ động bấm.
    def boot
      @runtime_load_errors = []
      # 1.9.504: Tự nạp công cụ sau khi SketchUp hoàn tất khởi động.
      # Giữ lệnh nạp thủ công làm phương án dự phòng nếu quá trình tự nạp gặp lỗi.
      UI.start_timer(1.5, false) do
        begin
          install_recovery_ui
          UI.start_timer(0.8, false) { auto_load_runtime }
        rescue StandardError, ScriptError => error
          @last_runtime_error = "AUTO_BOOT_SCHEDULE: #{error.class}: #{error.message}"
          log_runtime_diagnostic('AUTO_BOOT_SCHEDULE_ERROR', @last_runtime_error)
        end
      end
      @booted_once = true
      @restart_required = false
      true
    rescue StandardError, ScriptError => error
      @last_runtime_error = "SAFE_IDLE: #{error.class}: #{error.message}"
      puts "[TT safe idle] #{@last_runtime_error}"
      false
    end

    def auto_load_runtime
      return true if @auto_load_started
      @auto_load_started = true
      begin
        log_runtime_diagnostic('AUTO_LOAD_BEGIN', 'Tu dong nap module sau khi SketchUp khoi dong.')
        reload_runtime
        install_ui
        @booted_once = true
        @restart_required = false
        if @last_runtime_error.to_s.empty?
          log_runtime_diagnostic('AUTO_LOAD_END', 'OK')
          Sketchup.status_text = 'TRẦN TUẤN NỘI THẤT: Đã tự nạp công cụ và Toolbar.'
        else
          log_runtime_diagnostic('AUTO_LOAD_PARTIAL', @last_runtime_error)
          Sketchup.status_text = 'TRẦN TUẤN NỘI THẤT: Có mô-đun lỗi; xem runtime_diagnostics.log.'
        end
        true
      rescue StandardError, ScriptError => error
        @last_runtime_error = "AUTO_LOAD: #{error.class}: #{error.message}"
        log_runtime_diagnostic('AUTO_LOAD_ERROR', @last_runtime_error)
        puts "[TT auto load] #{@last_runtime_error}"
        Sketchup.status_text = 'TRẦN TUẤN NỘI THẤT: Tự nạp chưa thành công; dùng lệnh Nạp công cụ để khôi phục.'
        false
      end
    end

    def install_recovery_ui
      return true if @recovery_ui_installed
      load_cmd = UI::Command.new('Nạp công cụ TRẦN TUẤN') do
        UI.start_timer(0.2, false) do
          begin
            log_runtime_diagnostic('MANUAL_LOAD_BEGIN', 'Nguoi dung chu dong nap module.')
            reload_runtime
            install_ui
            @booted_once = true
            @restart_required = false
            log_runtime_diagnostic('MANUAL_LOAD_END', @last_runtime_error.to_s.empty? ? 'OK' : @last_runtime_error)
            unless @last_runtime_error.to_s.empty?
              UI.messagebox("Đã nạp giao diện nhưng có mô-đun lỗi và được bỏ qua:\n\n#{@last_runtime_error}")
            end
          rescue StandardError, ScriptError => load_error
            @last_runtime_error = "MANUAL_LOAD: #{load_error.class}: #{load_error.message}"
            log_runtime_diagnostic('MANUAL_LOAD_ERROR', @last_runtime_error)
            puts "[TT manual load] #{@last_runtime_error}"
          end
        end
      end
      load_cmd.tooltip = 'Nạp các mô-đun TRẦN TUẤN sau khi SketchUp đã mở ổn định'
      load_cmd.status_bar_text = 'Chủ động nạp công cụ; nếu có lỗi sẽ ghi runtime_diagnostics.log.'
      UI.menu('Extensions').add_item(load_cmd)
      @recovery_load_command = load_cmd
      @recovery_ui_installed = true
      true
    rescue StandardError => error
      puts "[TT recovery menu] #{error.class}: #{error.message}"
      false
    end
  end
end

TranTuanNoiThat.boot

# 1.9.350: refresh updater bootstrap after checksum recovery.