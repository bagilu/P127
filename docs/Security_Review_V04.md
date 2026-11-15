# P127 V0.4 安全審查

既有 RPC 採 SECURITY DEFINER，以支援不授予訪客資料表權限的 RPC-only 邊界。本次保留此設計，固定空 search_path，表名完整限定 p127_data，編輯 RPC 經 P127IsEditor 檢查 auth.uid() 與啟用資格。公開資料只允許 published 文章／已發布翻譯，未回傳 Editor 或 Reaction 明細。不存在動態 SQL；匿名可用 IsEditor、MediaReadable、GetContent(false)、Thank，GetContent(true) 有角色檢查。

此為既有 DEFINER 設計的例外說明，非書面核准紀錄。部署前仍需管理者審核函式 owner、完整回傳欄位與允許／拒絕案例，並確認正式環境授權。新設計若能安全使用 INVOKER，應優先採用；不可為改成 INVOKER 而開放直接表權限。

本次移至專案私有 schema 的 SQL 已於本機 PostgreSQL 相容環境驗證，不等於正式 PostgREST endpoint、Storage 或 Exposed Schemas 已驗證。請備份、staging 測試再核准正式變更。

P101 90 天清理、7 天識別、限流與管理權限由中央平台負責；未取得中央實測，本文不宣稱完成。網站聲明是目標與責任說明。
