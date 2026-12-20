# 喵喵速记 — Flutter iOS + Firebase + Python FastAPI (Cloud Run)

这是一套完整的多账本个人记账 Flutter iOS 工程与配套 Python FastAPI（Cloud Run）后端，包含以下三个核心页面：
- **记账**：顶部切换账本与月份，页面一分为二，左侧展示当月收入明细、右侧展示当月支出明细，支持快速记一笔与 Gemini 一句话识别
- **报表**：支持切换「全部账本汇总」及单个账本独立报表，按日 / 周 / 月 / 年查看收支趋势图表（`fl_chart`）、细分名目排行、各账本对比与 Gemini 智能趋势洞察
- **设置**：统一管理所有账本通用的「收入条目」与「支出条目」（增、删、改名）

---

## 一、云端配置信息（已与当前 Firebase 项目对齐）
- **Firebase Project ID**: `accounting-4a3a1`
- **Firestore Database ID**: `ai-studio-096cc372-14e8-421e-88d0-814b3cfda690`

---

## 二、部署 Python FastAPI 到 Google Cloud Run

```bash
cd backend_fastapi
gcloud run deploy ledgerflow-api \
  --source . \
  --region asia-southeast1 \
  --allow-unauthenticated \
  --set-env-vars GEMINI_API_KEY="你的_GEMINI_API_KEY",FIREBASE_PROJECT_ID="accounting-4a3a1"
```

部署成功后，会得到一个 HTTPS 地址（例如 `https://ledgerflow-api-xxxx.run.app`），将其填入 `lib/services/api_service.dart` 中的 `baseUrl`。

---

## 三、本地运行 Flutter iOS App（macOS + Xcode）

1. 在本地初始化并生成 iOS 原生平台目录（若使用本项目源码覆盖到新建工程中）：
   ```bash
   flutter create --platforms=ios --org com.yourname ledgerflow_app
   ```
   然后用本压缩包中的 `pubspec.yaml`、`lib/` 及 `ios/Runner/Info.plist` 覆盖对应文件。

2. 安装依赖：
   ```bash
   flutter pub get
   ```

3. 绑定 Firebase（生成 `lib/firebase_options.dart` 与 `ios/Runner/GoogleService-Info.plist`）：
   ```bash
   dart pub global activate flutterfire_cli
   flutterfire configure --project=accounting-4a3a1 --platforms=ios
   ```
   并在 `lib/main.dart` 中取消注释 `options: DefaultFirebaseOptions.currentPlatform` 的导入。

4. 配置 iOS 登录方式（Firebase Console → Authentication → Sign-in method）：
   - 开启 **Google 登录**，并将 `ios/Runner/GoogleService-Info.plist` 中的 `REVERSED_CLIENT_ID` 填入 `ios/Runner/Info.plist` 的 `CFBundleURLSchemes`。
   - 若需上架 App Store，建议同时开启 **Apple 登录（Sign in with Apple）**，并在 Xcode `Signing & Capabilities` 中添加 `Sign in with Apple`。

5. 在 iOS 模拟器或真机运行：
   ```bash
   cd ios && pod install && cd ..
   flutter run
   ```

6. 打包上传 App Store：
   ```bash
   flutter build ipa --release
   ```
   使用 Xcode Organizer 或 Apple **Transporter** 上传生成的 `.ipa` 至 App Store Connect 即可。
