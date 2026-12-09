{# 提出書類の一覧。pipelines/us_filings.py が submissions.zip の列ごとの配列を 1 書類 1 行にして data/filings.parquet に書く。取得したままの形 #}

select * from read_parquet('data/filings.parquet')
