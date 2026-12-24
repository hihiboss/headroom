# Headroom

macOS 메뉴 막대에서 Codex, Claude Code, Antigravity의 사용량과 한도 초기화 시간을 확인합니다.

![예시 계정으로 표시한 Headroom 메뉴 막대와 팝업](docs/light.png)

## 설치와 업데이트

macOS 14 이상에서 Apple Silicon과 Intel Mac을 지원합니다.

1. [최신 릴리스](https://github.com/hihiboss/headroom/releases/latest)에서 `Headroom-…-universal.zip`을 받아 압축을 풉니다.
2. 기존 Headroom을 종료하고 `Headroom.app`을 응용 프로그램 폴더로 옮깁니다.
3. 앱을 실행하고 메뉴 막대에서 Headroom 아이콘을 클릭합니다.

기존 수동 설치판은 한 번 직접 교체해야 합니다. GitHub 릴리스판은 새 버전을 자동으로 확인합니다. 설치까지 자동으로 하려면 **설정 → 앱 업데이트 → 자동 다운로드 및 설치**를 켜세요.

업데이트 목록과 ZIP은 Sparkle 서명으로 검증합니다. 현재 릴리스는 Apple Developer ID 서명과 공증을 받지 않아 macOS가 첫 실행을 차단할 수 있습니다.

## 사용량 연결

메뉴 막대 아이콘을 클릭하고 **설정 → 에이전트 표시 및 사용량 출처**를 여세요. 기본값인 **자동**은 [OpenCodex](https://opencodex.me/guides/desktop-app/)를 먼저 조회합니다. 앱을 찾지 못하면 **위치 선택**에서 신뢰하는 OpenCodex 앱이나 실행 파일을 선택하세요.

Headroom은 현재 사용자나 시스템이 소유한 실행 파일만 사용합니다. 그룹이나 다른 사용자가 파일을 수정할 수 있으면 실행하지 않습니다. 경로에 있는 폴더도 검사하며 macOS 관리자 그룹의 폴더 쓰기 권한은 허용합니다. CLI에는 홈, 사용자 이름, 언어, 임시 폴더와 검사한 검색 경로만 전달합니다. 환경 변수로 전달한 API 키는 사용할 수 없습니다.

| 에이전트 | OpenCodex 없이 연결하는 방법 |
| --- | --- |
| Codex | Codex CLI에 로그인하고 **기본 CLI**를 선택합니다. |
| Claude Code | **상태 표시줄 → 상태 표시줄 연결**을 선택하고 Claude Code를 다시 시작합니다. 첫 응답 후 사용량이 표시됩니다. |
| Antigravity | `agy`에 로그인하고 **기본 CLI → agy 조회 시작**을 선택합니다. |

- **설정 → 한도 표시**에서 사용량과 남은 사용량을 전환합니다. 기본값은 남은 사용량입니다. 총한도를 모르면 남은 횟수만 표시합니다.
- 메뉴 막대에는 5시간 한도를 우선 표시합니다. 주간 한도만 있으면 달력 아이콘이 나타납니다. 사용량 아래의 작은 글씨는 초기화까지 남은 시간입니다. 5시간 한도는 `2h 24m`, 주간 한도는 `3d 18h` 형식으로 표시합니다. 한도를 소진하면 확인 가능한 경우 사용량 대신 초기화까지 남은 시간을 표시합니다.
- 5분마다 자동으로 조회합니다. **⌘R**로 바로 새로고침할 수 있습니다. 별표는 조회에 실패해 이전 값을 표시한다는 뜻입니다.
- 계정이 여러 개면 카드에서 표시할 계정을 선택할 수 있습니다. 이 선택은 OpenCodex의 로그인이나 기존 대화에 영향을 주지 않습니다.

## 개인정보와 삭제

Headroom은 이 Mac의 CLI와 연결된 계정을 사용합니다. CLI는 사용량 조회를 위해 각 서비스에 접속할 수 있습니다. 화면을 공유하기 전에 계정 이름과 파일 경로를 가리세요.

메뉴를 처음 열면 Headroom은 다른 앱을 클릭할 때 메뉴를 닫기 위해 macOS에 클릭 감시기를 한 번 등록합니다. 메뉴가 닫혀 있으면 알림을 즉시 무시합니다. 클릭 위치나 대상 앱은 기록하지 않습니다.

Claude Code 상태 표시줄 연결을 승인하면 `~/.claude/settings.json`을 백업하고 상태 표시줄 명령을 변경합니다. `~/Library/Application Support/Headroom/`에는 도우미, 한도와 시각을 담은 `claude.json`, **설정 전체가 포함된 백업**이 저장됩니다. 백업은 공유하지 마세요.

**설정 → Claude Code 설정 백업 보관 기간**에서 7일, 30일(기본값), 90일 중 하나를 선택하세요. Headroom은 시작할 때와 실행 중 24시간마다 보관 기간이 지난 백업을 삭제합니다. 이전 버전에서 만든 백업도 포함합니다. 계속 보관할 백업은 새 버전을 처음 실행하기 전에 안전한 곳으로 옮기세요.

앱을 삭제하기 전 **상태 표시줄 연결 해제**를 선택하고 Claude Code를 다시 시작하세요. 기존 명령이 복원되고 도우미와 사용량 기록이 삭제됩니다. 복원을 확인한 뒤 **설정 → 백업 삭제… → 모두 삭제**를 선택하면 Headroom의 설정 백업을 즉시 삭제합니다.

## 개발

Swift 6이 포함된 Xcode 명령줄 도구와 Python 3이 필요합니다. 첫 빌드에서 Sparkle을 내려받습니다. 로컬 빌드는 현재 Mac의 아키텍처로 생성되며 기본적으로 자동 업데이트를 확인하지 않습니다.

```sh
make app
open "dist/Headroom.app"
```

- `make test`로 임시 계정과 CLI를 사용한 테스트를 실행합니다.
- `make test-memory`는 임시 계정과 CLI로 메뉴 막대를 100회 새로고침해 예열합니다. 이후 864회 연속 새로고침 전후에 앱의 힙과 물리 메모리 사용량, 열린 파일 디스크립터 수를 비교합니다. 864회는 5분 주기로 3일간 조회하는 횟수입니다. 조회 사이의 대기 시간은 생략합니다.
- `make test-menu-memory`는 예시 계정으로 메뉴를 60회 열고 닫습니다. 10회와 60회 닫은 뒤 macOS의 `heap` 도구로 관찰 객체 두 종류(`NSKeyValueDependency`, `NSKeyValueDependencyContext`)와 형식 이름에 `CGSBacktrace`가 포함된 항목을 셉니다. 세 항목 중 하나라도 늘면 검사가 실패합니다.
- `make test-updates`로 예시 화면과 업데이트 설정을 검증합니다. 디버그 빌드에서 설정 버튼을 10회 클릭하고 첫 회를 제외한 9회의 중앙값을 출력합니다. 클릭 직전부터 앱이 창 그리기 명령을 제출할 때까지 측정합니다.
- `make test-release`로 임시 키를 사용해 연속 두 버전의 서명과 검증을 테스트합니다.
- [보안 검사와 제보](SECURITY.md) · [서명 및 배포](docs/distribution.md)

Headroom은 독립 프로젝트입니다. 제품 아이콘은 [OpenAI Codex](https://openai.com/codex/), [Anthropic Claude Code](https://marketplace.visualstudio.com/items?itemName=anthropic.claude-code), [Google Antigravity](https://antigravity.google/press/)에서 가져왔습니다.
