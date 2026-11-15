# P127 V0.4 交付檢查 · 2026-11-15
基準 SHA 26fd944f8630c7c6b68d8bf3e8173a2cc0491150。狀態 PASS 為已測範圍，REVIEW 為正式部署前待驗收。此包不能當成完整合規驗收證明。

| QA | 狀態 | 證據與限制 |
|---|---|---|
|01|PASS / REVIEW|本機新裝／升級 11 表 RLS 開啟；正式 catalog 待查|
|02–03|PASS|前端僅 RPC；storage.from 為私有 Storage SDK 操作|
|04|REVIEW|SQL 移至 p127_data；正式 API 暴露 schema／endpoint 待驗|
|05–06|PASS / REVIEW|逐表撤權；本機匿名直接讀取拒絕、匿名管理拒絕、編輯者管理允許；正式權限待驗|
|07|REVIEW|公開函式既有完整文章／媒體欄位與管理需求需管理者複核；無 Editor／Reaction 明細回傳|
|08|PASS / REVIEW|本機安裝／升級 healthcheck 可執行；正式 grants 待驗|
|09|REVIEW|保留既有 DEFINER 例外；空 search_path／完整表名；待管理者書面審查|
|10|PASS / REVIEW|新表 UUID、不新增 sequence；包內無 service_role；正式環境待驗|
|11|REVIEW|已加 type=button 密碼切換、aria-pressed、預設遮蔽；瀏覽器互動待驗|
|12–13|PASS|config.js 排除；僅 P127 DDL，中央 P101 登錄另檔受控|
|14|REVIEW|完整前端、字型授權及 SQL；展示海報不在本次範圍|
|15|PASS|V0.4 CSS／JS cache busting|
|16|PASS / REVIEW|靜態順序：機構、Web Version、SDS；實際畫面待驗|
|17–23|N/A|本次未交付海報或作者個資|
|24|PASS / REVIEW|P101 href 存在且語意為可聚焦連結；鍵盤點擊待驗|
|25|PASS|共用腳本僅一組，data-project=P127，中央端點正確|
|26|REVIEW|獨立 defer 腳本無主程式相依；中央實際事件／故障模擬待驗|
|27|N/A|P101 平台負責，尚未取得驗收證據|
|28|PASS / REVIEW|中央登錄與唯讀驗證 SQL 已附；管理者尚未執行及確認事件|

SQL 本機測試：PGlite，分別從新安裝及 V0.3 原安裝升級；升級重跑成功，健康檢查 SQL 可解析執行。不是正式 Supabase 測試。
SVG 已渲染檢視。Chromium 因環境 socket 限制無法啟動，不能宣稱完成桌機／手機視覺及登入測試。
