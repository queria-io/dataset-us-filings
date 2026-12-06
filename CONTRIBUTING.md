# ビルドと更新

データセットの概要は [README.md](README.md) にあります。ここにはこのリポジトリでデータセットをビルド・更新する手順を書きます。

## ビルド

```bash
git clone https://github.com/queria-io/dataset-shared.git shared  # 更新は git -C shared pull
uv sync
scripts/build.sh   # fdl checkout → python main.py → fdl commit
```

毎回、SEC の一括ファイル（companyfacts.zip 約 1.4GB・submissions.zip 約 1.6GB）をまるごと取得し直して、表を作り直します。取得は数十秒、Parquet への変換は 4 コアで 3〜4 分、dbt のビルドは 3〜4 分です。

- `pipelines/us_filings.py` が ZIP の中の会社ごとの JSON を Parquet にします。値（companyfacts）は 100 社ずつ別のファイルに、並列に書きます。メモリを抑えるため、行の辞書は作らずに列ごとのリストで組み立てます
- 会社と提出書類（submissions）は、companyfacts にある会社の分だけを取り出します

SEC は User-Agent に名前と連絡先のメールを求め、無いと 403 を返します（[Accessing EDGAR Data](https://www.sec.gov/search-filings/edgar-search-assistance/accessing-edgar-data)）。`pipelines/us_filings.py` の `USER_AGENT` を使い、環境変数 `SEC_USER_AGENT` で変えられます。

Apply は毎日 18 時 23 分（日本時間）に動くよう設定しています。SEC は一括ファイルを米国東部時間の午前 3 時ごろに作り直します。

## PR でのビルド確認

Build ワークフローを手で回すと、公開せずに取得と `dbt build` だけを流します（`ci/profiles.yml` の手元の DuckDB ファイルに作る）。
