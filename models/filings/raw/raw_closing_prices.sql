{# 受渡しの未了のファイルの行。pipelines/closing_prices.py が data/closing_prices.parquet に書く。取得したままの形 #}

select * from read_parquet('data/closing_prices.parquet')
