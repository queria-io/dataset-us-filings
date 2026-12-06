{# 会社の情報。pipelines/us_filings.py が submissions.zip の会社の JSON から data/companies.parquet に書く。取得したままの形 #}

select * from read_parquet('data/companies.parquet')
