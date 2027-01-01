/**
 * 编辑页参数（Index → Edit 路由传参）
 */
export interface EditParams {
  pageFiles: string[];
  title: string;
  category: string;
  docId: string | null;
  text: string;
}
