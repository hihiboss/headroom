# macOS 배포와 자동 업데이트

## 설치 경고를 해결하는 방법

현재 `make app`은 이 Mac에서 개발할 때 쓰는 임시 서명을 적용합니다. 다른 Mac에서 다운로드한 앱은 Gatekeeper가 개발자 신원과 공증을 확인합니다. 사용자가 보안 설정에서 예외를 추가하지 않아도 설치할 수 있게 하려면 **Developer ID Application 서명과 Apple 공증**을 거친 ZIP을 배포하세요. 공증을 마쳐도 macOS가 첫 실행 여부를 묻는 일반 확인 창은 표시될 수 있습니다. [Apple의 앱 열기 안내](https://support.apple.com/ko-kr/102445)

### 최초 준비

1. Apple Developer Program 팀의 Developer ID Application 인증서와 해당 개인 키를 배포용 Mac의 키체인에 준비하세요. `security find-identity -v -p codesigning`으로 확인합니다.
2. Xcode의 `notarytool`과 `stapler`를 사용할 수 있어야 합니다. 필요하면 `export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"`로 이 터미널에서만 Xcode 경로를 지정하세요.
3. `xcrun notarytool store-credentials "Headroom-Notary"`를 실행하고 대화형 안내에 따라 인증 정보를 키체인에 보관하세요. 비밀번호나 키를 Git, 앱 번들, 명령 인수에 넣지 마세요.

### 릴리스마다 실행

`Info.plist`의 표시 버전과 빌드 번호를 올린 뒤 저장소 루트에서 실행하세요. 아래 인증서 이름은 실제 키체인 항목으로 바꾸세요. 이 명령은 빌드한 앱을 Apple에 제출합니다.

```sh
export DEVELOPER_ID="Developer ID Application: 개발자 이름 (팀 ID)"
export NOTARY_PROFILE="Headroom-Notary"
make notarize
```

스크립트가 테스트를 실행하고 새 임시 폴더에서 앱을 빌드합니다. Capture와 앱을 순서대로 강화된 런타임과 타임스탬프로 서명합니다. Apple이 승인하면 공증 티켓을 앱에 첨부하고 검증한 뒤 `dist`에 `-notarized.zip`으로 끝나는 파일을 만듭니다. 성공한 실행에서 출력된 파일만 배포하세요. 이전 버전의 앱을 실행한 적이 없는 Mac에서 브라우저로 받아 최초 실행을 확인하세요. 앱을 수정하거나 다시 서명하면 공증 절차도 다시 진행해야 합니다. [Apple 공증 절차](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

## 자동 업데이트 권장안

Headroom 1.3에는 자동 업데이트가 포함되어 있지 않습니다. 직접 배포하는 메뉴 막대 앱에는 [Sparkle 2](https://sparkle-project.org/documentation/)가 적합합니다. 기존 버전은 자동 업데이트 기능을 넣은 첫 버전으로 한 번 수동 교체해야 합니다.

1. Swift Package Manager로 Sparkle 2를 추가합니다. 현재 Makefile은 실행 파일만 복사하므로 Sparkle.framework를 심볼릭 링크와 함께 `Contents/Frameworks`에 포함하고 실행 파일의 검색 경로에 `@executable_path/../Frameworks`를 추가해야 합니다. 내장 실행 파일, XPC 서비스와 프레임워크 서명을 확인한 뒤 외부 앱을 서명하고 공증하세요.
2. Sparkle의 `generate_keys`로 Ed25519 키를 한 번 생성합니다. 개인 키는 배포용 키체인에 보관하고 공개 키만 `SUPublicEDKey`에 넣습니다. `SUFeedURL`에는 HTTPS로 제공되는 고정 appcast.xml 주소를 지정합니다. appcast는 버전, 다운로드 주소와 업데이트 서명을 담은 목록입니다.
3. 앱을 실행할 때 `MenuController`가 `SPUStandardUpdaterController`를 생성하고 유지하게 합니다. 설정 창에 수동 업데이트 확인과 자동 확인·설치 선택 항목을 둡니다. 자동 확인과 자동 설치는 별도 옵션입니다. [Sparkle 설정](https://sparkle-project.org/documentation/customization/)
4. 최종 공증 ZIP으로 `generate_appcast`를 실행합니다. 버전별 ZIP을 먼저 올리고 서명이 포함된 appcast를 마지막에 교체합니다. 같은 URL의 ZIP을 덮어쓰면 기존 피드의 서명과 일치하지 않을 수 있습니다. [Sparkle 배포 절차](https://sparkle-project.org/documentation/publishing/)
5. 공개 배포라면 GitHub Releases에 버전별 ZIP을, GitHub Pages에 피드를 둘 수 있습니다. 비공개 저장소를 유지하려면 Tailnet의 HTTPS 서버에서 피드와 ZIP을 함께 제공할 수 있습니다. GitHub 개인 토큰을 Headroom에 넣지 마세요. 현재 단일 파일 공유 주소는 피드와 여러 버전을 제공하지 않습니다.
6. 이전 빌드에서 새 빌드로 업데이트한 뒤 메뉴 막대 복귀, 설정 유지, 변조된 파일 거부, 오프라인 동작을 확인합니다.
