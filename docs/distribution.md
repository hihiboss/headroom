# Headroom 배포

개발용 빌드는 `make app`으로 만듭니다. 외부 배포에는 Apple Developer ID 서명과 공증을 권장합니다. 자동 업데이트를 제공하려면 Sparkle 서명 키와 업데이트 주소도 필요합니다.

## 최초 설정

1. 배포용 Mac에 [Developer ID Application 인증서](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)와 개인 키를 설치합니다.
2. `xcrun notarytool store-credentials "Headroom-Notary"`로 [공증 자격 증명](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)을 키체인에 저장합니다.
3. 자동 업데이트를 처음 구성할 때만 아래 명령으로 [Sparkle 서명 키](https://sparkle-project.org/documentation/)를 생성합니다. 기존에 배포한 앱은 같은 키를 계속 사용하세요.

```sh
make app
".build/artifacts/sparkle/Sparkle/bin/generate_keys" --account local.headroom.menubar
```

개인 키는 저장소와 앱 번들 밖에 보관하고 암호화해 백업하세요. 기존 파일 키를 사용한다면 `HEADROOM_KEY_FILE`에 개인 키 파일 경로를, `HEADROOM_PUBLIC_KEY`에 공개 키를 지정합니다.

## 새 버전 배포

1. `Info.plist`의 `CFBundleShortVersionString`과 `CFBundleVersion`을 올립니다.
2. `make security`와 `make test-updates`를 실행합니다.
3. 아래 예시를 실제 배포 주소와 인증서 이름으로 바꿉니다. `make notarize`는 테스트와 빌드 후 앱을 Apple에 제출합니다.

```sh
export DEVELOPER_ID="Developer ID Application: 개발자 이름 (팀 ID)"
export NOTARY_PROFILE="Headroom-Notary"
export HEADROOM_FEED_URL="https://updates.example.org/headroom/appcast.xml"
export HEADROOM_DOWNLOAD_URL="https://downloads.example.org/headroom/"
make notarize
```

업데이트 목록과 ZIP을 같은 경로에 게시하면 `HEADROOM_DOWNLOAD_URL`을 생략합니다. 수동 설치만 제공하면 두 URL 모두 생략합니다. 주소는 앱이나 업데이트 목록에 포함되므로 토큰이나 개인 호스트 이름을 넣지 마세요.

수동 설치용 ZIP은 `dist/`에 생성됩니다. 업데이트 주소나 공개 키가 없는 버전은 한 번 직접 교체해야 합니다.

## 자동 업데이트 게시

1. `dist/updates/`의 버전별 ZIP을 먼저 게시합니다. 이미 서명한 ZIP을 다시 압축하지 마세요. 이 앱은 [Sparkle의 패키지 설치 관련 보안 공지](https://github.com/sparkle-project/Sparkle/security/advisories/GHSA-gcjm-h3jh-p2vc)에 따라 `.app`을 담은 ZIP만 사용합니다.
2. 다운로드한 ZIP의 SHA-256이 빌드 결과와 일치하면 서명된 `appcast.xml`을 고정 주소에 게시합니다.
3. 이전 버전에서 **설정 → 앱 업데이트 → 지금 확인**으로 설치와 재실행을 확인합니다.
