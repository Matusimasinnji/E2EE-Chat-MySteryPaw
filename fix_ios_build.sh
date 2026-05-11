#!/bin/bash
# iOS Build Fix Script

echo "🔧 Fixing iOS build issues..."

cd apps/flutter_app

# 1. Clean Flutter cache
echo "📦 Cleaning Flutter cache..."
flutter clean

# 2. Get Flutter dependencies
echo "📥 Getting Flutter dependencies..."
flutter pub get

# 3. Clean iOS build cache
echo "🧹 Cleaning iOS build cache..."
rm -rf ios/Pods
rm -rf ios/Podfile.lock
rm -rf ios/Flutter/Flutter.framework
rm -rf ios/Flutter/Flutter.podspec
rm -rf build/

# 4. Regenerate iOS build files
echo "🔨 Regenerating iOS build files..."
flutter pub get
cd ios
pod repo update --silent 2>/dev/null || true
pod install --repo-update
cd ..

echo "✅ iOS build environment fixed!"
echo "Now try: flutter build ios --release --no-codesign"
