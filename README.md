# P127 台灣四山之路 · V0.4
Taiwan Four Mountains Route · SBI-P-SDS v3.7 更新套件

以 GitHub bagilu/P127 V0.3（26fd944f8630c7c6b68d8bf3e8173a2cc0491150）為基礎。
保留原有雙語、文章、照片、回應與 P130 帳號中心。

## 本次更新
- 首頁與分類頁文字背景：原創 SVG 薄霧山稜、淡日與四個停留點；純裝飾，非地理路線圖。手機降低濃度，不阻擋點擊。
- 頁尾依機構識別、Web Version V0.4、SBI-P-SDS v3.7 排列；好玩實驗室連回 P101。
- 密碼顯示／隱藏按鍵，預設遮蔽；保留 P130 註冊及密碼管理入口。
- P101 共用分析腳本僅載入一次，代碼 P127，附雙語隱私告知及中央登錄／驗證 SQL。
- 11 張資料表隔離至 p127_data，RPC 保留 public 原名；RLS 與逐表撤權保持啟用。

## 既有站升級
1. 備份 Supabase，先於測試環境驗證。請勿對既有站執行 00 安裝或 08 seed，以免重設文章。
2. 審閱 docs/Security_Review_V04.md，於測試環境執行 database/10_P127_Upgrade_V04.sql，再執行 database/99_P127_HealthCheck.sql。此檔不刪除資料列；會搬移本專案資料表及替換 RPC。正式環境尚未執行。
3. Supabase API Exposed Schemas 保留需要的 RPC schema；不得加入 p127_data。不可因本專案移除其他專案必要 schema。
4. P101 授權管理者在中央 Supabase 執行 database/P127_P101_Analytics_Register.sql 與 P127_P101_Analytics_Verify.sql。這是共用平台治理，不是 P127 自動 migration，也不由訪客執行。Origin 已依 bagilu/P127 GitHub Pages 核對為 https://bagilu.github.io。
5. 將本資料夾根目錄前端檔案部署至 P127。保留既有 config.js；新環境才把 config-sample.js 複製為 config.js 並填公開 URL 與金鑰。禁止加入 service_role。
6. 驗證手機／桌機、P130 連結、管理登入、密碼切換、文章讀寫／照片與匿名拒絕案例；於 P101 後台確認首頁、重新整理及停留事件。共用服務故障時仍須可使用。

## 新環境
先執行 database/00_P127_Install.sql，再依 09_P127_AuthorizeEditor.sql 指定編輯者。不要再執行舊版安裝。其他步驟同上。

## 驗證與狀態
本機 SQL 測試已通過新安裝、升級、重複升級、RLS／角色允許與拒絕；詳見 docs/QA_V04.md。
本 ZIP 是待部署驗收套件，不代表正式 Supabase、P101 中央治理或完整 v3.7 合規已驗收。
實際瀏覽器環境受啟動限制，桌機／手機畫面與互動需部署前複核。
舊版 docs/Validation.md、tests/integration.test.mjs 是基準歷史，不能當作 V0.4 通過證明。

## 素材
assets/mountains-route.svg 是本次原創可編輯向量；docs/P127_Vector_Preview.png 是圖案預覽。既有 fonts/ 保留原授權檔；未新增第三方圖像。
