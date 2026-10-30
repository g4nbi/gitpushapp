# GitPush

Aplikasi iOS (SwiftUI, iOS 16+) untuk push file/folder ke GitHub, browse repo, edit file,
commit, dan kelola branch. Build unsigned IPA lewat GitHub Actions.

## Build
1. Upload semua isi folder ini ke repo GitHub (pastikan `.github/workflows/build.yml` ikut).
2. Actions -> "Build IPA" jalan otomatis (atau Run workflow manual).
3. Ambil `GitPush.ipa` dari Releases atau Artifacts.

## Login
- Buat OAuth App di https://github.com/settings/developers
  (Homepage URL & callback bebas), centang **Enable Device Flow**.
- Salin Client ID, isi di layar login (bagian OAuth App) atau di `Sources/Config.swift`.
- Alternatif: login pakai Personal Access Token (scope `repo`, `workflow`, `delete_repo`).
