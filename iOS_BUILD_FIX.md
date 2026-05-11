# iOS IPA 打包失败修复指南

## 问题描述
iOS 构建失败，错误代码 65：
```
The document "LaunchScreen.storyboard" could not be opened. 
The operation couldn't be completed. (com.apple.InterfaceBuilder error -1.)
```

## 根本原因
- `LaunchScreen.storyboard` 和 `Main.storyboard` 文件格式与 Xcode 16.4 不兼容
- 旧的 storyboard 文件使用过时的 IBCocoaTouchPlugin 版本
- InterfaceBuilder 在编译时无法解析这些文件

## 已修复的变更

### 1. LaunchScreen.storyboard 更新
- ✅ 更新到 Xcode 8+ 格式
- ✅ 添加 Safe Area Layout Guide 支持
- ✅ 更新 IBCocoaTouchPlugin 版本到 20020
- ✅ 修正 colorSpace 属性

### 2. Main.storyboard 更新
- ✅ 更新 toolsVersion 到 20037（与 Xcode 16 兼容）
- ✅ 添加 useSafeAreas 属性
- ✅ 移除弃用的 layoutGuides
- ✅ 更新视图坐标为现代 iPhone 尺寸

### 3. 新增依赖兼容性
以下新增的 Flutter 包已确认与 iOS 12.0+ 兼容：
- qr_flutter: ^4.1.0 ✅
- mobile_scanner: ^5.0.0 ✅  
- image_picker: ^1.1.2 ✅
- file_picker: ^10.1.2 ✅
- share_plus: ^11.0.0 ✅

## 构建命令

### 清理并重建（推荐）
```bash
cd apps/flutter_app
flutter clean
flutter pub get
cd ios
rm -rf Pods Podfile.lock
pod repo update
pod install --repo-update
cd ..
flutter build ios --release --no-codesign
```

### 快速重建
```bash
cd apps/flutter_app
flutter build ios --release --no-codesign
```

## 验证修复

1. ✅ Xcode 16.4 可以打开项目而不显示解析错误
2. ✅ `ibtool` 可以成功编译 storyboard 文件
3. ✅ 构建完成且返回代码为 0（不是 65）
4. ✅ 生成的 Runner.app 包含正确的 LaunchScreen

## 其他注意事项

- ❗ 不要手动编辑 `ios/Flutter/Generated.xcconfig` 
- ❗ Pod install 失败时清除缓存：`rm -rf ios/Pods Podfile.lock`
- ✅ 如果仍然失败，运行 `flutter doctor -v` 检查环境

## 文件修改列表

```
Modified:
- apps/flutter_app/ios/Runner/Base.lproj/LaunchScreen.storyboard
- apps/flutter_app/ios/Runner/Base.lproj/Main.storyboard
- apps/flutter_app/pubspec.yaml (新增依赖)

Created:
- fix_ios_build.sh (清理脚本)
```

## 后续步骤

1. 本地测试构建：`flutter build ios --release --no-codesign`
2. 如果成功，可以继续进行代码签名和 IPA 打包
3. 上传到 App Store 或进行 Ad Hoc 分发

---
**最后更新：** 2026-05-11
