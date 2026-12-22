---
sidebar_position: 11
title: プロビジョニングプロファイル
---

# プロビジョニングプロファイル

すべてのプロファイルコマンドはインタラクティブモードに対応しています。引数はオプションです。

## 一覧

```bash
ascelerate profiles list
ascelerate profiles list --type IOS_APP_STORE --state ACTIVE
```

## 詳細

```bash
ascelerate profiles info
ascelerate profiles info "My App Store Profile"
```

## ダウンロード

```bash
ascelerate profiles download
ascelerate profiles download "My App Store Profile" --output ./profiles/
```

## 作成

```bash
# 完全にインタラクティブ
ascelerate profiles create

# 非インタラクティブ
ascelerate profiles create --name "My Profile" --type IOS_APP_STORE --bundle-id com.example.MyApp --certificates all
```

`--certificates all` は、該当するファミリー（distribution、development、またはDeveloper ID）のすべての証明書を使用します。シリアル番号で指定することもできます：`--certificates ABC123,DEF456`。

## 削除

```bash
ascelerate profiles delete
ascelerate profiles delete "My App Store Profile"
```

## 再発行

プロファイルを削除し、該当するファミリーの最新の証明書で再作成して再発行します：

```bash
# インタラクティブ：すべてのプロファイルから選択（ステータス表示あり）
ascelerate profiles reissue

# 名前を指定して特定のプロファイルを再発行
ascelerate profiles reissue "My Profile"

# すべての無効なプロファイルを再発行
ascelerate profiles reissue --all-invalid

# 状態に関係なくすべてのプロファイルを再発行
ascelerate profiles reissue --all

# すべてを再発行し、dev/adhocにはすべての有効なデバイスを使用
ascelerate profiles reissue --all --all-devices

# 自動検出の代わりに特定の証明書を使用
ascelerate profiles reissue --all --to-certs ABC123,DEF456
```

`--to-certs` を指定しない場合、各プロファイルにはそれまでの証明書だけでなく、そのタイプに合うすべての証明書が付きます。`--to-certs` はシリアル番号または名前で証明書を指定し（名前は1つの証明書に対応している必要があります）、すべてのプロファイルがそれを含められる必要があります。開発用とアドホックのプロファイルは、プロファイルのプラットフォームに合う範囲で、自身の有効なデバイスを維持するか、`--all-devices` で有効なすべてのデバイスを受け取ります。これらはすべて、プロファイルを削除する前に確認されます。

期限切れの証明書は、`--to-certs` の有無にかかわらず、再発行したプロファイルに含まれません。

複数のプロファイルが同じ名前を持つ場合、`delete` と `reissue` はその名前を拒否し、該当するプロファイルを一覧表示します。名前を付けずにコマンドを実行し、一覧から選択してください。

## その他のオプション

上の例に出てこないオプション：

- `profiles create` `--devices`：デバイス名または UDID（カンマ区切り）、または all（開発用とアドホックのプロファイル）
