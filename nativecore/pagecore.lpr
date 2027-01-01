library pagecore;

{ PageStraighten 共享核心库：Lazarus/FPC 编译为 pagecore.dll（Windows）/
  libpagecore.so（Linux/Android）/ pagecore.dylib（macOS）。
  导出函数声明在 pagecore_api.pas，C 头文件为 pagecore.h。 }

{$mode objfpc}{$H+}

uses
  pagecore_api;

exports
  pc_version name 'pc_version',
  pc_init name 'pc_init',
  pc_shutdown name 'pc_shutdown',
  pc_free name 'pc_free',

  pc_image_load_file name 'pc_image_load_file',
  pc_image_from_buffer name 'pc_image_from_buffer',
  pc_image_info name 'pc_image_info',
  pc_image_to_buffer name 'pc_image_to_buffer',
  pc_image_width name 'pc_image_width',
  pc_image_height name 'pc_image_height',
  pc_image_free name 'pc_image_free',

  pc_doc_load name 'pc_doc_load',
  pc_doc_page_count name 'pc_doc_page_count',
  pc_doc_get_page name 'pc_doc_get_page',
  pc_doc_free name 'pc_doc_free',

  pc_default_quad name 'pc_default_quad',
  pc_quad_skew_angle name 'pc_quad_skew_angle',

  pc_detect_page_turn name 'pc_detect_page_turn',
  pc_estimate_skew name 'pc_estimate_skew',
  pc_rotate90 name 'pc_rotate90',
  pc_auto_detect_quad name 'pc_auto_detect_quad',
  pc_deskew name 'pc_deskew',
  pc_perspective name 'pc_perspective',
  pc_remove_background name 'pc_remove_background',
  pc_correct_image name 'pc_correct_image',

  pc_dewarp_estimate name 'pc_dewarp_estimate',
  pc_dewarp_apply name 'pc_dewarp_apply',
  pc_dewarp_free name 'pc_dewarp_free',

  pc_export_image name 'pc_export_image',
  pc_export_pdf name 'pc_export_pdf',
  pc_batch_run name 'pc_batch_run',

  pc_ocr_find name 'pc_ocr_find',
  pc_ocr_set_search_dir name 'pc_ocr_set_search_dir',
  pc_ocr_image name 'pc_ocr_image',
  pc_ocr_analyze name 'pc_ocr_analyze',
  pc_table_export name 'pc_table_export',

  pc_archive_default_root name 'pc_archive_default_root',
  pc_archive_categories name 'pc_archive_categories',
  pc_archive_suggest name 'pc_archive_suggest',
  pc_archive_list name 'pc_archive_list',
  pc_archive_add name 'pc_archive_add',
  pc_archive_delete name 'pc_archive_delete',
  pc_archive_move name 'pc_archive_move',
  pc_make_thumbnail name 'pc_make_thumbnail',

  pc_stamp_default_options name 'pc_stamp_default_options',
  pc_stamp_load_master name 'pc_stamp_load_master',
  pc_stamp_free_master name 'pc_stamp_free_master',
  pc_stamp_page_has name 'pc_stamp_page_has',
  pc_stamp_render_page name 'pc_stamp_render_page',

  pc_text_render_available name 'pc_text_render_available',
  pc_text_mark name 'pc_text_mark',
  pc_text_mark_at name 'pc_text_mark_at',
  pc_seal_mark name 'pc_seal_mark',
  pc_text_seal_png name 'pc_text_seal_png',
  pc_stamp_compose_date name 'pc_stamp_compose_date',

  pc_invoice_build_pdf name 'pc_invoice_build_pdf',

  pc_mark_line name 'pc_mark_line',
  pc_mark_rect name 'pc_mark_rect',
  pc_mark_ellipse name 'pc_mark_ellipse',
  pc_mark_freehand name 'pc_mark_freehand',

  pc_sponsor_qr name 'pc_sponsor_qr',

  pc_remove_shadow name 'pc_remove_shadow',
  pc_enhance_filter name 'pc_enhance_filter';

begin
end.
