{# 取得したファイルの記録。pipelines/us_filings.py が data/source_file.parquet に書く。取得したままの形 #}

select * from read_parquet('data/source_file.parquet')
