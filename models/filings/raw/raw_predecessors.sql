{# 番号の変わった会社と、前の会社の組。pipelines/predecessors.py が data/predecessors.parquet に書く #}

select * from read_parquet('data/predecessors.parquet')
