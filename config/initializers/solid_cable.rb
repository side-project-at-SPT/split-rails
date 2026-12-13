# Solid Cable 4.1 的廣播是批次寫入：broadcast 只把訊息丟進佇列，由背景執行緒稍後寫進資料表。
# process 結束時它不會自己把佇列寫完，rails runner、rake task 或部署時關閉的 Puma
# 剛廣播的訊息會直接遺失（Phase 5b R-3 實測：runner 廣播完馬上結束，0 筆寫入）。
# shutdown 會等佇列寫完；沒用過 ActionCable 的 process 呼叫也無害（broadcaster 是用到才建立）。
at_exit { ActionCable.server.pubsub.shutdown }
