# TalktoFit 3Dフォーム試作（作業版のみ）

2026-12-29、既存のSETKEEP記録画面とフォーム動画を維持したまま3種目だけを試用する。最新配布Build42への統合は未実施。親はBuild41ベースのプレートロード追加作業版 `c690d5a540c95c09cd50449ab0c956441fc6ade4`。本番・TestFlight・Galaxy配布への反映はしない。

| SETKEEP ID | TalktoFit ID | 既存素材 |
| --- | --- | --- |
| bench_press | barbell-bench-press | Vitalを残す |
| wall_sit | wall-sit | 自作を残す |
| plate_loaded_bench_press | lever-lying-chest-press-plate-loaded | 未設定の筋肉説明を残す |

種目マスター・検索別名・動画マッピング・履歴・DBには変更なし。候補65件や新規種目53件を一括登録しない。プレートロード立位ショルダープレスを座位の素材に紐付けない。動作の同一性、特にマシンの軌道・姿勢は人が実際に見てから確定する。

## 実行方法

作業版の独立したチェックアウトでのみ試す。Node 22以上、Flutter SDK、従来のライセンス購入素材（既存ビルドと同じローカル配置）が必要。Mac・実機での手順:

```sh
git clone --depth 1 --branch v2.2.4 https://github.com/cihataykas/talktofit-3d-exercises.git /tmp/setkeep-talktofit-v2.2.4
(cd /tmp/setkeep-talktofit-v2.2.4 && npm ci --ignore-scripts --no-audit --no-fund)
node tool/talktofit_preview/build.mjs /tmp/setkeep-talktofit-v2.2.4 assets/talktofit_preview
flutter pub get
flutter test test/talktofit_preview_test.dart
flutter run --debug --dart-define=SETKEEP_TALKTOFIT_PREVIEW=true
```

ジェネレーターは固定のコミット `61230a8e997d0199d31db7978fc77ba22f13c1dd` と変更のない上流追跡ファイルを確認し、必要な男女のクリップ、rig、肌テクスチャ、機器（各12ファイル）をHTMLに内包する。HTMLのファイル単位のCSPとfetch制限、Flutterのナビゲーション制限により外部通信は不要。専用ページには回転、スロー、再生/一時停止、体格切替、筋肉表示、よくある誤りとの比較を置く。上流のTalktoFitライセンス、gym3d、three.jsのMIT通知を各HTMLのライセンス欄に収める。上流のブランドやロゴは流用しない。

フラグは既定false。未対応OS（Web/デスクトップ）、HTML欠落でボタンは出ない。Android/iOSでもローカルWebViewの読込失敗なら元の画面に戻れる。既存動画は変更せず、試用は別ページなので既存のルート制御で動画を停止する。最小OSバージョンは変更しないが、具体的なWebGL実機互換性は未検証。

生成HTMLはGitの追跡対象外。配布ビルドではこの作業版を使わず、試作用HTMLを含めないこと（フラグがfalseでも、手動生成したHTMLはpubspecのアセットディレクトリに含まれる）。今後採用するなら共有rig/skinなどを重複格納しない方式にする。今回の3HTMLは合計約20.3MBで、全682種目のサイズを表すものではない。

## 実行済みの確認

上流固定版のnpm ci、およびNode/Viteで3HTMLへのビルドに成功。実際のHTMLの埋め込み素材を読み戻し、元ファイルとバイト一致、rigハッシュ、機器、肌テクスチャ、フレーム数、対象筋の整合性を確認。上流のSkin計算を各種目・男女・正しいフォームと3種類の間違い・3フレームで実行（6テスト、72姿勢）。全て有限の点座標、対象筋表示データが空でないことを確認した。

| ファイル | bytes |
| --- | ---: |
| bench_press.html | 7,349,856 |
| wall_sit.html | 6,354,784 |
| plate_loaded_bench_press.html | 6,579,576 |

再検証（任意のカタログ試験用フォルダで実施）:

```sh
cp tool/talktofit_preview/embedded_data.test.ts /tmp/setkeep-talktofit-v2.2.4/web/test/setkeep_embedded_data.test.ts
export SETKEEP_PREVIEW_DIR="$(pwd)/assets/talktofit_preview"
(cd /tmp/setkeep-talktofit-v2.2.4 && ./node_modules/.bin/vitest run --root web test/setkeep_embedded_data.test.ts)
```

## 残りのゲート

- Cloudブラウザから隔離ローカル試作HTMLを開けなかった（localhost接続不可、file URL非対応）。WebGLの画面表示・回転・比較操作を未確認。
- CloudにFlutter SDKがなく、Flutterテスト／ビルド、Android・iOS実機の試用画面表示、古い機種へのフォールバック、前画面復帰時に意図しない再生がないことは未確認。
- 現行Build42の実開発ツリーへの適用、署名、配布なし。Mac再接続後に最新コードへ差分適用し、端末で検証する。
- 上流PROVENANCE.mdはv2を独自生成としMITライセンスを示すが、v1の削除経緯や第三者素材の来歴は配布前に改めて確認する。正式採用前に作業姿勢を実視認し、筋肉表示は参考情報として扱う。
