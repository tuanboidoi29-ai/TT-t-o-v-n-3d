# encoding: UTF-8
module TranTuanNoiThat
  # Nạp file không hard-code .rb để bản phát hành mã hóa vẫn nạp được.
  tt_runtime_load = lambda do |stem|
    base = File.join(ROOT, stem.to_s)
    next false unless %w[.rbe .rbs .rb].any? { |ext| File.file?(base + ext) }
    Sketchup.load(base)
    true
  rescue StandardError => error
    puts "[TT runtime load #{stem}] #{error.class}: #{error.message}"
    false
  end

  tt_runtime_load.call('grain_standard_2440_fix')
  tt_runtime_load.call('grain_reload_v351_fix')
  tt_runtime_load.call('grain_production_v350')
  tt_runtime_load.call('grain_production_v350_hotfix')
  tt_runtime_load.call('grain_reload_v351_fix')
  tt_runtime_load.call('license_rsa_offline_v200')
  tt_runtime_load.call('license_rsa_offline_v201_patch')
  tt_runtime_load.call('license_rsa_offline_v202_patch')
  tt_runtime_load.call('layout_stats_v040_compat')
  tt_runtime_load.call('layout_stats_v040_patch')
  tt_runtime_load.call('layout_stats_v040_compat')
  tt_runtime_load.call('layout_stats_v050_stable_preview')
  tt_runtime_load.call('layout_stats_v060_compact_scope')
  tt_runtime_load.call('layout_stats_v070_export_split')
  tt_runtime_load.call('layout_stats_v080_five_pages')
  tt_runtime_load.call('layout_stats_v081_cut_offset_fix')

  remove_const(:VERSION) if const_defined?(:VERSION, false)
  VERSION = '1.9.720'.freeze

  module Settings
    extend self

    def show
      if @dialog && @dialog.visible?
        @dialog.bring_to_front
        return
      end
      @dialog = UI::HtmlDialog.new(dialog_title: 'TRẦN TUẤN - CÀI ĐẶT CHUNG', preferences_key: 'TranTuanNoiThat.Settings', scrollable: true, resizable: true, width: 540, height: 700, style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog.set_file(File.join(TranTuanNoiThat::ROOT, 'ui', 'settings.html'))
      @dialog.add_action_callback('ready') { |_ctx| sync }
      @dialog.add_action_callback('save') do |_ctx, json|
        data = JSON.parse(json)
        thickness = data['thickness'].to_f
        raise 'Độ dày phải lớn hơn 0.' unless thickness.finite? && thickness > 0
        diameter = data['round_tool_diameter'].to_f
        raise 'Đường kính dao bo góc phải lớn hơn 0.' unless diameter.finite? && diameter > 0

        TranTuanNoiThat.save_setting('thickness', thickness)
        TranTuanNoiThat::Contact.save_settings(data['contact_offset_mm'], data['contact_instance_prefix'], data['contact_layer_name']) if defined?(TranTuanNoiThat::Contact)
        TranTuanNoiThat::Round.set_tool_diameter(diameter) if defined?(TranTuanNoiThat::Round)
        TranTuanNoiThat.save_setting('auto_update', !!data['auto_update'])
        TranTuanNoiThat.save_setting('update_channel', data['channel'].to_s)
        %w[board box drawer round grain layout_stats contact].each do |feature|
          TranTuanNoiThat.save_setting("feature_#{feature}", !!data["feature_#{feature}"])
        end
        TranTuanNoiThat.refresh_feature_commands
        notify('Đã lưu và áp dụng cài đặt. Đường kính dao và R cung đã cập nhật.', 'ok')
      rescue StandardError => error
        notify(error.message, 'error')
      end
      @dialog.add_action_callback('check_update') { |_ctx| TranTuanNoiThat::Updater.check(true) }
      @dialog.add_action_callback('reload') do |_ctx|
        ok = TranTuanNoiThat.reload_runtime
        notify(ok ? 'Đã nạp lại hệ thống.' : 'Nạp lại thất bại.', ok ? 'ok' : 'error')
      end
      @dialog.show
    end

    def sync
      payload = {
        version: TranTuanNoiThat.current_version,
        thickness: TranTuanNoiThat.setting('thickness', 18.0),
        round_tool_diameter: (defined?(TranTuanNoiThat::Round) ? TranTuanNoiThat::Round.tool_diameter : TranTuanNoiThat.setting('round_tool_diameter', 6.0)),
        contact_offset_mm: TranTuanNoiThat.setting('contact_offset_mm', 0.1),
        contact_instance_prefix: TranTuanNoiThat.setting('contact_instance_prefix', 'ABF_'),
        contact_layer_name: TranTuanNoiThat.setting('contact_layer_name', 'HANEN'),
        auto_update: TranTuanNoiThat.setting('auto_update', true),
        channel: TranTuanNoiThat.setting('update_channel', 'stable'),
        feature_board: TranTuanNoiThat.feature_enabled?(:board),
        feature_box: TranTuanNoiThat.feature_enabled?(:box),
        feature_drawer: TranTuanNoiThat.feature_enabled?(:drawer),
        feature_round: TranTuanNoiThat.feature_enabled?(:round),
        feature_grain: TranTuanNoiThat.feature_enabled?(:grain),
        feature_layout_stats: TranTuanNoiThat.feature_enabled?(:layout_stats),
        feature_contact: TranTuanNoiThat.feature_enabled?(:contact)
      }
      @dialog.execute_script("window.setSettings(#{JSON.generate(payload)})")
    end

    def notify(message, kind = 'ok')
      return unless @dialog && @dialog.visible?
      @dialog.execute_script("window.notice(#{JSON.generate(message.to_s)}, #{JSON.generate(kind)})")
    end
  end
end
