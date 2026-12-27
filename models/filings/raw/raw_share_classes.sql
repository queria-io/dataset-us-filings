{# 年次報告書の表紙にある、株式の種類ごとの株数。pipelines/cover_pages.py が data/share_classes.parquet に書く #}

select * from read_parquet('data/share_classes.parquet')
