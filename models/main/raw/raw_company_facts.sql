{# XBRL の値。pipelines/us_filings.py が companyfacts.zip を会社 100 社ずつ data/facts/<n>.parquet に書く。取得したままの形 #}

select * from read_parquet('data/facts/*.parquet')
