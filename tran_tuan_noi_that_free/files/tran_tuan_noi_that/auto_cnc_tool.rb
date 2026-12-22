# encoding: UTF-8
require 'sketchup.rb'
require 'csv'
require 'fileutils'

module TranTuanNoiThat
  module AutoCNC
    extend self
    DICT = 'TT_AUTOCNC'.freeze

    def mm(value)
      (value.to_f * 25.4).round(2)
    end

    def part_name(entity, index)
      name = entity.name.to_s.strip
      name = entity.definition.name.to_s.strip if name.empty? && entity.respond_to?(:definition)
      name = "CHI_TIET_#{format('%03d', index)}" if name.empty?
      name
    rescue StandardError
      "CHI_TIET_#{format('%03d', index)}"
    end

    def roots
      model = Sketchup.active_model
      selected = model.selection.to_a.select do |e|
        (e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)) && e.valid?
      end
      selected = model.entities.to_a.select do |e|
        (e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)) && e.valid? && !(e.respond_to?(:hidden?) && e.hidden?)
      end if selected.empty?
      selected
    end

    def scan
      entities = roots
      raise 'Không tìm thấy Group/Component. Hãy chọn cấu kiện hoặc để trống vùng chọn để quét đối tượng cấp ngoài.' if entities.empty?
      entities.each_with_index.map do |entity, index|
        dims = [mm(entity.bounds.width), mm(entity.bounds.depth), mm(entity.bounds.height)].sort.reverse
        thickness = dims.last
        {
          'STT' => index + 1,
          'TEN_CHI_TIET' => part_name(entity, index + 1),
          'DAI_MM' => dims[0],
          'RONG_MM' => dims[1],
          'DAY_MM' => thickness,
          'KIEU' => entity.is_a?(Sketchup::Group) ? 'Group' : 'Component',
          'PERSISTENT_ID' => (entity.persistent_id rescue entity.entityID)
        }
      end
    end

    def export_csv(rows)
      path = UI.savepanel('Lưu danh sách cấu kiện AUTO CNC', '', 'AUTO_CNC_DANH_SACH.csv')
      return false unless path
      headers = rows.first.keys
      CSV.open(path, 'w:UTF-8') do |csv|
        csv << headers
        rows.each { |row| csv << headers.map { |key| row[key] } }
      end
      UI.messagebox("Đã xuất #{rows.length} cấu kiện:\n#{path}\n\nĐây là bảng dữ liệu đầu vào; chưa phải đường chạy dao G-code.")
      true
    rescue StandardError => error
      UI.messagebox("Không xuất được CSV: #{error.class}: #{error.message}")
      false
    end

    def show
      rows = scan
      html_rows = rows.map do |r|
        "<tr><td>#{r['STT']}</td><td>#{CGI.escapeHTML(r['TEN_CHI_TIET'])}</td><td>#{r['DAI_MM']}</td><td>#{r['RONG_MM']}</td><td>#{r['DAY_MM']}</td><td>#{r['KIEU']}</td></tr>"
      end.join
      dialog = UI::HtmlDialog.new(dialog_title: 'AUTO CNC – QUÉT CẤU KIỆN', preferences_key: 'TT_AutoCNC', width: 820, height: 560, resizable: true, style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog = dialog
      dialog.add_action_callback('export_csv') { |_ctx| export_csv(rows) }
      html = <<~HTML
        <!doctype html><html lang="vi"><meta charset="utf-8"><style>
        body{font:14px Arial,sans-serif;padding:18px;color:#222}h2{margin:0 0 8px}
        .note{background:#fff4d6;padding:10px;border-radius:6px;margin:12px 0}
        table{border-collapse:collapse;width:100%;font-size:13px}th,td{border:1px solid #ddd;padding:8px;text-align:left}
        th{background:#eee;position:sticky;top:0}button{padding:10px 16px;background:#245b9e;color:white;border:0;border-radius:5px;cursor:pointer}
        </style><h2>AUTO CNC – DANH SÁCH CẤU KIỆN</h2>
        <div>Đã quét: <b>#{rows.length}</b> Group/Component.</div>
        <div class="note"><b>Lưu ý:</b> Dài/Rộng/Độ dày đang suy ra từ hộp bao hình học (BoundingBox). Cần kiểm tra lại chiều vân, mặt gia công và độ dày thực tế trước khi lập đường chạy dao. Chức năng hiện xuất bảng CSV, chưa phát sinh G-code NCStudio.</div>
        <table><thead><tr><th>STT</th><th>Tên chi tiết</th><th>Dài (mm)</th><th>Rộng (mm)</th><th>Dày (mm)</th><th>Loại</th></tr></thead><tbody>#{html_rows}</tbody></table>
        <p><button onclick="sketchup.export_csv()">XUẤT DANH SÁCH CSV</button></p></html>
      HTML
      dialog.set_html(html)
      dialog.show
      true
    rescue StandardError => error
      UI.messagebox("AUTO CNC: #{error.class}: #{error.message}")
      false
    end
  end
end
