# Headroom 배포

## GitHub Releases

PR에서 `security`와 `tests` 검사를 통과하고 검토 대화를 해결한 뒤 `main`에 병합합니다. 저장소 소유자만 `vX.Y.Z` 형식의 릴리스 태그를 만들 수 있습니다. 태그는 변경하거나 삭제할 수 없으므로 커밋과 버전을 먼저 확인하세요. 예를 들어 최신 버전이 1.5.0이면 다음과 같이 배포합니다.

```sh
git switch main
git pull --ff-only
git tag -a "v1.5.1" -m "Headroom 1.5.1"
git push origin "v1.5.1"
```

[Release 워크플로](https://github.com/hihiboss/headroom/actions/workflows/release.yml)에서 검사 결과와 태그의 커밋을 확인하세요. 소유자가 **Review deployments**에서 `release`를 선택하고 승인해야 빌드와 서명이 시작됩니다. 태그를 만든 소유자가 직접 승인할 수 있습니다. 승인 절차는 관리자도 건너뛸 수 없습니다.

워크플로는 Apple Silicon과 Intel을 지원하는 앱을 빌드합니다. 버전은 태그에서 가져오고 빌드 번호는 이전 업데이트 목록을 기준으로 올립니다. 소스의 `Info.plist`는 수정할 필요가 없습니다.

앱은 [최신 업데이트 목록](https://github.com/hihiboss/headroom/releases/latest/download/appcast.xml)을 읽습니다. 목록에는 해당 태그의 ZIP 주소가 들어갑니다. 워크플로는 이전 목록과 새 파일의 서명을 검증하고 ZIP과 목록을 함께 게시한 뒤 공개 다운로드를 원본과 비교합니다.

GitHub는 변경 방지 설정을 켠 뒤 게시한 릴리스의 태그와 첨부 파일을 잠급니다. 이미 게시한 버전을 고칠 때는 더 높은 버전의 태그를 푸시하세요. 게시 전에 실패한 경우에는 원인과 릴리스 초안 유무를 먼저 확인하세요.

## 서명 설정

GitHub의 `release` 환경에는 `v*.*.*` 태그만 허용합니다. 다음 값은 같은 [Sparkle 키 쌍](https://sparkle-project.org/documentation/)을 사용합니다.

| 이름 | 저장 위치 | 내용 |
| --- | --- | --- |
| `SPARKLE_PUBLIC_KEY` | 환경 변수(Variables) | 앱에 포함할 공개 키 |
| `SPARKLE_PRIVATE_KEY` | 환경 비밀값(Secrets) | `generate_keys -x`로 내보낸 파일의 내용 |

기존 키를 계속 사용하고 개인 키는 저장소 밖에 암호화해 백업하세요. 첫 배포 후 키를 임의로 바꾸면 설치된 앱이 새 업데이트를 검증할 수 없습니다.

## Apple 서명과 공증

GitHub 빌드는 임시 코드 서명을 사용합니다. Sparkle 서명은 [Apple 공증](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)을 대신하지 않습니다.

Developer ID Application 인증서가 있는 Mac에서는 다음 명령으로 별도 공증 빌드를 만들 수 있습니다. `make notarize`는 앱을 Apple에 제출합니다.

```sh
xcrun notarytool store-credentials "Headroom-Notary"
export DEVELOPER_ID="Developer ID Application: 개발자 이름 (팀 ID)"
export NOTARY_PROFILE="Headroom-Notary"
make notarize
```

로컬에서 별도 업데이트 목록을 만들 때는 `HEADROOM_FEED_URL`과 필요한 경우 ZIP 경로인 `HEADROOM_DOWNLOAD_URL`을 지정합니다. 파일 키를 사용하면 `HEADROOM_KEY_FILE`과 `HEADROOM_PUBLIC_KEY`도 설정합니다. URL에 토큰을 넣지 마세요.
