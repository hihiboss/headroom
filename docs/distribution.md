# macOS 배포와 Sparkle 2

Headroom은 두 종류의 서명을 사용합니다. macOS는 **Developer ID Application 서명과 Apple 공증**으로 배포자를 확인하고 앱의 안전성을 검사합니다. Headroom은 **Sparkle의 Ed25519 서명**으로 업데이트 목록과 ZIP이 배포 후에 바뀌지 않았는지 확인합니다. 첫 설치에서 개발자 확인 경고를 해결하려면 Apple 서명과 공증이 필요합니다. 공증을 마쳐도 일반적인 첫 실행 확인은 표시될 수 있습니다. [Apple의 앱 열기 안내](https://support.apple.com/ko-kr/102445)

## 처음 읽는 분을 위한 안내

예를 들어 메뉴 막대 앱을 1.4에서 1.5로 업데이트할 때 세 가지를 확인합니다.

| 확인하는 내용 | 방법 | 필요한 이유 |
| --- | --- | --- |
| 어디서 받나요? | 배포 주소 | Sparkle이 새 버전 목록을 읽고 ZIP을 받습니다. |
| 누가 배포한 파일인가요? | Sparkle 서명 | 배포용 Mac이 개인 키로 서명합니다. 설치된 앱은 공개 키로 서명을 검사합니다. 다른 사람이 서버의 ZIP만 바꿔도 검증에 실패합니다. |
| macOS에서 개발자를 확인할 수 있나요? | Apple 서명과 공증 | 처음 설치할 때도 macOS가 개발자를 확인하고 공증 결과를 검사합니다. |

**Tailnet**은 허용된 기기끼리 통신하는 사설망입니다. Tailnet에 연결된 기기 사이의 통신은 암호화됩니다. 이 안에서 HTTP를 사용하면 별도 서버 인증서가 필요 없습니다. Headroom은 지정된 기기만 HTTP로 허용하고 업데이트 서명도 확인합니다. [Tailscale 암호화 안내](https://tailscale.com/docs/concepts/tailscale-encryption)

**Tailscale HTTPS**를 추가하면 macOS가 서버의 인증서도 확인합니다. 발급한 인증서에 포함된 기기 이름과 Tailnet 도메인은 공개 기록에 남습니다. 이 기록을 통해 앱이나 사용량 데이터에 접근할 수는 없습니다. [서버 이름 공개 범위](https://tailscale.com/docs/how-to/set-up-https-certificates)

**개인 키**는 새 업데이트에 서명할 때만 필요합니다. 설치하는 Mac에서는 개인 키나 AI 계정 비밀번호를 입력하지 않습니다. 개인 키가 유출되면 다른 사람도 업데이트를 서명할 수 있습니다. [macOS 키체인](https://support.apple.com/en-gb/guide/mac-help/kychn002/26/mac/26)은 앱의 키 접근을 관리합니다. 소유자 전용 파일은 다른 사용자 계정의 접근을 제한하지만 같은 사용자 권한의 프로그램이 읽을 수 있습니다.

배포를 보류하려면 주소와 공개 키를 지정하지 않고 빌드하세요. 이때는 업데이트 서버에 접속하지 않습니다. 나중에 자동 업데이트를 사용하려면 주소와 공개 키를 넣어 배포한 버전으로 한 번 교체하세요.

### 개인용 Mac 두 대에서 쓸 때의 권장 설정

처음에는 공증한 앱으로 시작하세요. 배포 서버의 접근 범위는 필요한 기기와 포트로 제한하고 서명 키는 키체인에 보관하세요. **자동으로 확인**을 켜고 **자동 다운로드 및 설치**를 끄면 새 버전이 나왔을 때 설치 여부를 선택할 수 있습니다. 설치 버튼을 누르는 것만으로 파일의 안전성을 확인할 수는 없습니다. 서명 검사는 계속 필요합니다.

아래 중요도는 두 Mac을 본인이 관리하고 Tailnet 접근을 제한한 상황에서 사고가 났을 때의 영향을 기준으로 합니다.

| 중요도 | 상황 | 대응 방법 |
| --- | --- | --- |
| 매우 높음 | 개인 키와 배포 경로가 함께 유출되면 악성 업데이트가 전달될 수 있습니다. | 서명용 Mac에서만 키를 사용하세요. 가능하면 배포 서버를 분리하세요. 의심되는 경우 게시를 중단하세요. |
| 높음 | 첫 설치 파일에 신뢰할 수 있는 Apple 서명과 공증이 없으면 배포자를 확인하기 어렵습니다. | Apple 서명과 공증을 마친 파일을 사용하세요. 내려받은 ZIP의 SHA-256도 별도 경로로 받은 값과 비교할 수 있습니다. |
| 중간 | 서명 키를 잃으면 기존 앱이 새 업데이트를 거부할 수 있습니다. | 복구용 키를 암호화해 별도로 백업하고 복원 절차를 확인하세요. |
| 중간 | 배포 서버만 공격받아도 새 버전을 숨기거나 오래된 목록을 계속 제공할 수 있습니다. | 서버 쓰기 권한을 제한하고 배포 후에 실제 버전과 서명을 확인하세요. |
| 낮음 | 서버가 꺼지면 새 버전 확인이 지연됩니다. | 사용량 조회는 그대로 쓸 수 있습니다. 연결이 복구되면 다시 확인하세요. |

Tailnet 내부 HTTP에는 별도 TLS 서버 인증이 없습니다. 이 방식은 Tailscale 연결과 기기 접근 통제를 전제로 합니다. 일반 인터넷에는 HTTPS를 사용하세요. Tailscale HTTPS가 필요하고 서버 이름에 개인 정보가 있다면 인증서를 발급하기 전에 공개 가능한 이름을 고르세요. [Tailscale 보안 권장 사항](https://tailscale.com/docs/reference/best-practices/security)

## 배포용 Mac에 Apple 인증서 준비하기

1. Apple Developer Program 팀의 **계정 소유자**로 로그인합니다. ZIP으로 배포하는 앱에는 **Developer ID Application**을 사용합니다. **Developer ID Installer**는 설치 패키지용입니다. [Apple의 Developer ID 인증서 안내](https://developer.apple.com/kr/help/account/certificates/create-developer-id-certificates/)
2. 배포용 Mac에서 키체인 접근을 엽니다. **키체인 접근 → 인증서 지원 → 인증 기관에 인증서 요청**에서 이메일과 이름을 입력하고 **디스크에 저장**을 선택합니다. 생성한 인증서 서명 요청 파일(CSR)을 보관합니다. [CSR 만들기](https://developer.apple.com/help/account/certificates/create-a-certificate-signing-request)
3. [Apple Developer 인증서 목록](https://developer.apple.com/account/resources/certificates/list)에서 **+ → Developer ID Application**을 선택합니다. CSR을 업로드하고 생성한 `.cer` 파일을 내려받습니다.
4. CSR을 만든 Mac에서 `.cer` 파일을 열어 로그인 키체인에 설치합니다. `security find-identity -v -p codesigning` 결과에 팀의 Developer ID Application 항목이 있는지 확인합니다. 인증서와 짝을 이루는 개인 키도 이 Mac에 있어야 합니다.
5. `xcrun --find notarytool`과 `xcrun --find stapler`로 공증 도구를 확인합니다. `xcrun notarytool store-credentials "Headroom-Notary"`를 실행해 인증 정보를 키체인에 저장합니다. 암호와 개인 키는 Git에 넣지 마세요.

## Sparkle 서명 키와 배포 주소 설정하기

같은 앱의 다음 버전에도 **기존 서명 키**를 사용하세요. 개인 키는 안전한 위치에 암호화해 별도로 백업하세요. 분실하면 기존 사용자가 앱을 직접 교체해야 할 수 있습니다. [Sparkle 설정](https://sparkle-project.org/documentation/)

### 키체인을 쓰는 새 배포

처음 배포할 때만 저장소 루트에서 다음 명령을 실행합니다. 첫 빌드에서 Swift Package Manager가 Sparkle 2를 받습니다. 서명 도구는 개인 키를 키체인에 저장합니다. 빌드 스크립트가 같은 계정의 공개 키를 읽어 앱에 넣습니다.

```sh
make app
".build/artifacts/sparkle/Sparkle/bin/generate_keys" --account local.headroom.menubar
```

### 기존 파일 키로 배포

파일 키를 이미 사용 중이라면 새 키를 만들지 마세요. 개인 키는 저장소와 앱 번들 밖에 두세요. 디렉터리 권한은 `0700`, 개인 키 파일 권한은 `0600`으로 유지하세요. 이 권한은 파일 내용을 암호화하지 않습니다. 예시 경로는 실제 저장 위치에 맞추세요.

```sh
export HEADROOM_KEY_FILE="$HOME/Library/Application Support/Headroom Signing/headroom.ed25519"
export HEADROOM_PUBLIC_KEY="$(<"$HOME/Library/Application Support/Headroom Signing/headroom.pub")"
```

키체인에 저장할 수 있게 되면 `".build/artifacts/sparkle/Sparkle/bin/generate_keys" --account local.headroom.menubar -f "$HEADROOM_KEY_FILE"`로 기존 키를 가져올 수 있습니다. `-p`로 조회한 공개 키가 기존 앱의 `SUPublicEDKey`와 같은지 확인한 뒤 두 환경 변수를 해제하세요.

### 배포 주소

`HEADROOM_FEED_URL`은 앱이 조회할 고정 주소입니다. 업데이트 목록인 `appcast.xml`에는 버전과 ZIP 주소 및 서명이 들어갑니다. URL에 계정 정보나 토큰을 넣지 마세요. ZIP을 같은 경로에 두면 `HEADROOM_DOWNLOAD_URL`은 생략하세요.

```sh
export HEADROOM_FEED_URL="https://updates.example.org/headroom/appcast.xml"
export HEADROOM_DOWNLOAD_URL="https://downloads.example.org/headroom/"
```

기본 배포 방식은 HTTPS입니다. Tailnet 내부에서 파일별로 서버를 따로 쓴다면 `TAILNET_HOST`에 배포용 Mac의 전체 MagicDNS 이름을 지정한 뒤 다음처럼 포트를 구분할 수 있습니다.

```sh
export HEADROOM_FEED_URL="http://${TAILNET_HOST}:4174/appcast.xml"
export HEADROOM_DOWNLOAD_URL="http://${TAILNET_HOST}:4175/"
```

이 경우 배포용 Mac의 Tailscale IP에만 바인딩하세요. 앱은 지정한 MagicDNS 호스트 한 곳에만 HTTP 예외를 추가합니다. 이 호스트 이름과 공개 키는 배포된 앱에 포함됩니다. Headroom은 업데이트 목록의 서명과 압축 해제 전 ZIP 서명을 모두 확인합니다. 서명 오류가 오래 지속돼도 미검증 목록을 허용하지 않습니다. [Sparkle 보안 설정](https://sparkle-project.org/documentation/customization/)

## 버전마다 빌드하고 게시하기

1. `Info.plist`에서 `CFBundleShortVersionString`과 `CFBundleVersion`을 올립니다. Sparkle은 빌드 번호로 새 버전을 판별합니다.
2. 이전 절의 키와 배포 주소를 설정합니다. 테스트에는 `make test`와 `make test-updates`를 사용합니다.
3. Apple 인증서와 공증 자격 증명이 준비됐다면 아래 명령을 실행합니다. 이 명령은 빌드한 앱을 Apple에 제출합니다.

```sh
export DEVELOPER_ID="Developer ID Application: 개발자 이름 (팀 ID)"
export NOTARY_PROFILE="Headroom-Notary"
make notarize
```

스크립트는 Sparkle의 XPC 서비스와 도우미, 프레임워크, Headroom의 Capture 도우미, 앱 순서로 서명합니다. Apple이 승인하면 공증 티켓을 첨부하고 `stapler`와 `spctl`로 검증합니다. `dist`에 수동 설치용 공증 ZIP을 생성합니다. 업데이트 주소가 있으면 공증이 끝난 앱으로 업데이트 목록과 버전별 ZIP도 생성합니다. [Apple 공증 안내](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

공증 전 내부 테스트에서는 `make app && make appcast`로 임시 서명 앱과 Sparkle 배포 파일을 생성할 수 있습니다. Apple 공증을 마치지 않은 앱은 처음 실행할 때 Gatekeeper가 차단할 수 있습니다. 서명 검사를 끄지 마세요.

### 게시 순서

1. `dist/updates/Headroom-<버전>-<빌드>-<아키텍처>.zip`을 다운로드 주소에 먼저 게시합니다. ZIP을 다시 압축하거나 같은 이름의 기존 파일을 덮어쓰지 마세요.
2. 게시한 ZIP이 원본과 같은지 SHA-256으로 확인합니다. 파일별 서버를 쓰면 새 ZIP에 별도 포트를 사용하고 이전 버전의 ZIP은 기존 주소에서 유지하세요.
3. `dist/updates/appcast.xml`을 고정 주소에 마지막으로 게시합니다. 서명된 XML을 수정하면 검증에 실패합니다. 서버가 직접 제공하는 폴더와 빌드 폴더를 분리하세요.
4. 이전 버전에서 **설정 → 앱 업데이트 → 지금 확인**으로 설치하고 재실행합니다. 설정 유지, 메뉴 막대 복귀, 최신 버전 판정까지 확인합니다. 1.3 이하에는 Sparkle이 없으므로 최초 한 번은 수동으로 교체합니다. [Sparkle 게시 절차](https://sparkle-project.org/documentation/publishing/)

`Sparkle.framework`는 내부 심볼릭 링크를 사용합니다. 서버에는 `.app` 폴더 대신 `ditto`가 만든 ZIP 하나를 올리세요. 심볼릭 링크를 평범한 파일로 바꾸면 서명이나 프레임워크 로딩이 깨질 수 있습니다.
