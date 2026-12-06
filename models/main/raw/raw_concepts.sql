{# 科目のラベルと説明。pipelines/us_filings.py が companyfacts.zip から会社ごとに data/concepts/<n>.parquet に書く。取得したままの形 #}

select * from read_parquet('data/concepts/*.parquet')
