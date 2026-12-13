# Headroom

Know how much AI you have left.

macOS 14 이상에서 실행하는 메뉴 막대 앱입니다. 이 폴더의 빌드는 Apple Silicon용이며 로컬 임시 서명을 사용합니다. Apple 공증은 받지 않았습니다.

## 실행과 계정 선택

1. 설치할 Mac에서 OpenCodex를 실행하세요. [OpenCodex 데스크톱 앱](https://opencodex.me/guides/desktop-app/)을 사용하면 별도 CLI 설치가 필요 없습니다.
2. `dist/Headroom.app`을 여세요. ZIP 파일로 받았다면 압축을 풀고 앱을 응용 프로그램 폴더로 옮긴 뒤 실행하세요.
3. 메뉴 막대에서 에이전트 아이콘 또는 Headroom 계기판을 클릭하세요. Dock에는 아이콘이 표시되지 않습니다.

Headroom 1.3은 Codex, Claude Code, Antigravity 모두 **OpenCodex를 우선 조회**합니다. 앱을 실행한 Mac의 기존 계정을 읽습니다. 다른 Mac의 계정이나 인증 정보는 앱에 포함되지 않습니다.

계정이 여러 개라면 카드의 계정 메뉴에서 계정별 잔여량을 비교하세요. 계정 이름과 한도는 OpenCodex의 계정 ID로 연결합니다. 같은 이름이 여러 개면 ID에서 만든 네 자리 구분 기호가 붙습니다. 계정이 두 개면 다른 계정의 대표 잔여량도 카드에서 바로 볼 수 있습니다.

- **최근 사용**은 조회 직전 5분 안에 OpenCodex가 집계한 Codex 사용량을 기준으로 합니다. 가장 최근에 사용량이 기록된 1분 동안 계정 하나만 식별되면 그 계정을 우선 표시합니다. 여러 계정이 같은 분에 사용됐거나 집계가 불완전하면 추정하지 않습니다. 이 집계는 특정 대화에 한정되지 않습니다.
- **OpenCodex 선택**은 OpenCodex가 현재 선택한 계정입니다. 기존 대화는 다른 계정을 계속 쓸 수 있습니다. Codex의 최근 사용 계정을 확인할 수 없을 때와 Claude Code, Antigravity에서는 이 선택을 따릅니다. Codex 직접 연결 모드에서는 기본 로그인을 사용합니다.
- **Codex 앱**은 OpenCodex에 등록된 Codex 기본 로그인입니다. 계정 메뉴의 **잔여량 감소**와 비교 행의 ↘ 표시는 직전 조회보다 같은 기간의 잔여량이 줄었다는 뜻입니다. 공용 계정의 다른 사용자가 썼을 수도 있습니다.
- **표시 고정**은 사용자가 계정 메뉴에서 직접 고른 계정입니다. 고정은 Headroom을 종료하거나 자동 표시로 돌아갈 때까지 유지됩니다. Headroom은 OpenCodex의 로그인이나 계정 선택을 바꾸지 않습니다.

여러 계정 중 어떤 계정도 확인할 수 없으면 **표시할 계정 선택**을 누르세요. 목록 순서나 잔여율로 계정을 임의로 고르지 않습니다.

## 잔여량 읽기

- 메뉴 막대에는 조회된 에이전트의 아이콘과 **5시간 잔여율**이 표시됩니다. **설정 → 메뉴 막대**에서 한 에이전트만 표시할 수도 있습니다.
- 상세 화면에서 5시간 한도와 주간 한도를 각각 확인하세요. 5시간 값이 없고 주간 값만 있으면 메뉴 막대에 달력 아이콘과 주간 잔여율을 표시합니다. 누락된 값은 추정하지 않습니다.
- 대표값이 0%이고 초기화 시각이 있으면 시계 아이콘과 남은 시간을 표시합니다. 초기화 시각을 모르면 0%를 유지합니다. 상세 행에는 원래 잔여율도 표시합니다.
- 한 기간에 모델 그룹이 여러 개면 해당 기간에서 가장 낮은 잔여율을 대표값으로 사용합니다. 모델 그룹별 값은 카드에서 확인하세요.
- 잔여율이 1% 미만인 양수는 `<1%`로 표시합니다. 그 외 비율은 소수점 아래를 버립니다. 10% 이하인 수치는 빨간색으로 강조합니다.
- 초기화까지 남은 시간에 포인터를 올리면 정확한 시각을 볼 수 있습니다. 초기화 시각이 지난 값은 숨깁니다. 초기화 시각을 받지 못한 값은 조회 후 한 시간 동안만 표시합니다.
- 5분마다 조회합니다. 여러 계정이 연결된 에이전트는 마지막 조회 후 5초 이상 지나 메뉴를 열면 다시 확인합니다. 새로고침 버튼이나 ⌘R로 즉시 조회할 수 있습니다. 조회에 실패해 이전 값을 표시할 때는 별표(*)를 붙입니다.

## 설정 창과 OpenCodex 위치

메뉴 막대 팝업의 왼쪽 아래 **설정**을 클릭하거나 팝업이 열려 있는 동안 ⌘,를 누르세요. 변경 사항은 바로 저장됩니다.

1. **OpenCodex**에서 실행 파일 경로를 확인하세요. Headroom은 실행 중인 OpenCodex 앱, 사용자 및 시스템 응용 프로그램 폴더의 `OpenCodex.app`, 데스크톱 앱의 `~/.opencodex-desktop/bin/ocx`, 일반적인 CLI 설치 경로와 NVM 경로를 확인합니다.
2. 자동으로 찾지 못하면 **위치 선택…**을 클릭하세요. Finder에서 `OpenCodex.app` 자체를 선택하거나 설치된 `ocx` 또는 `opencodex` 실행 파일을 선택하세요. 경로를 아는 경우 파일 선택 창에서 ⇧⌘G로 입력할 수 있습니다.
3. **다시 확인**을 클릭하세요. **실행 파일 확인됨**은 실행할 파일을 찾았다는 뜻입니다. 계정 수와 연결 상태는 **사용량 출처**에서 확인하세요.

직접 선택한 위치는 다음 실행에도 유지합니다. 앱 경로가 변경되면 **자동으로 찾기**로 돌아가거나 새 위치를 지정하세요. 파일을 실행할 때 Headroom은 터미널의 셸 초기화 파일을 불러오지 않습니다.

## 사용량 출처와 문제 해결

**설정 → 사용량 출처**에서 에이전트별로 자동, OpenCodex만, 기존 연결 중 하나를 선택할 수 있습니다. 자동 모드에서 OpenCodex 조회가 실패하면 Codex는 기본 CLI를 조회합니다. Claude Code와 Antigravity는 기존 연결이 활성화돼 있을 때만 사용합니다. 여러 계정을 이미 확인했거나 표시를 고정한 경우에는 이전 값을 유지하고 오류를 표시합니다.

OpenCodex에서 조회하는 명령은 다음과 같습니다. 출력에 계정 정보가 포함될 수 있으므로 원문을 외부에 공유하지 마세요.

```sh
ocx account list openai --quota --json
ocx account list anthropic --quota --json
ocx account list google-antigravity --quota --json
```

계정이 여러 개면 `ocx account current <provider> --json`으로 선택을 확인합니다. Codex의 계정별 토큰 집계는 아래 명령으로 조회합니다. OpenCodex가 지원하는 최소 범위는 6시간입니다. Headroom은 이 중 최근 5분만 사용합니다. OpenCodex 버전에 따라 계정 표시용 ID와 집계에 쓰이는 익명 ID를 연결할 수 없을 때가 있습니다. 이 경우 **최근 사용**으로 표시하지 않습니다.

```sh
ocx companion timeline --hours 6 --bucket-minutes 1 --grouping modelAccount --metric total --aggregation sum --json
```

- **재인증 필요**가 표시되면 OpenCodex에서 해당 계정의 인증 상태를 확인하세요. Headroom은 로그인이나 계정 전환을 실행하지 않습니다.
- **등록된 계정이 없습니다**가 표시되면 위 명령에서 해당 제공자의 계정이 반환되는지 확인하세요. Antigravity는 OpenCodex의 `google-antigravity` 계정을 조회합니다. 로컬 ACP 프로필 목록만으로는 사용량을 확인할 수 없습니다.
- Headroom은 인증 토큰과 대화 내용을 읽지 않습니다. OpenCodex 계정 목록, 사용량 집계와 한도는 메모리에서만 처리합니다.

### 기존 연결을 직접 선택할 때

- Codex는 `codex app-server`의 `account/rateLimits/read`를 호출합니다.
- Antigravity는 [Google의 사용량 명령](https://antigravity.google/docs/cli/commands/usage/)인 `agy usage --json`을 사용합니다. 로그인 후 **agy 조회 시작**을 선택하세요.
- Claude Code는 [상태 표시줄의 rate_limits 필드](https://code.claude.com/docs/en/statusline)를 사용합니다. **상태 표시줄 연결…**을 승인하면 Headroom은 `~/.claude/settings.json`을 백업하고 상태 표시줄 명령을 변경합니다. 기존 명령은 원래 입력을 그대로 받습니다. Claude Code를 다시 시작하고 첫 응답을 받은 뒤 확인하세요. Headroom은 15초마다 저장된 값을 읽습니다. 설정 파일의 들여쓰기와 키 순서는 달라질 수 있습니다. 심볼릭 링크나 표준 JSON이 아닌 설정 파일은 자동으로 수정하지 않습니다.

상태 표시줄 연결을 사용했다면 `~/Library/Application Support/Headroom/`에 도우미, 사용량과 시각을 담은 `claude.json`, 설정 백업이 저장됩니다. 백업에는 기존 설정 전체가 들어 있으므로 외부에 공유하지 마세요. 앱을 삭제하기 전에 **설정 → 사용량 출처 → Claude Code → 상태 표시줄 연결 해제**를 선택하고 Claude Code를 다시 시작하세요. 연결을 해제하면 기존 명령을 복원하고 도우미와 사용량 파일을 삭제합니다. 설정 백업은 남습니다.

## 아이콘과 색상

Codex는 OpenAI의 ChatGPT macOS 앱에 포함된 Codex 라이트·다크 아이콘을 사용합니다. Claude Code는 [Anthropic의 공식 VS Code 확장](https://marketplace.visualstudio.com/items?itemName=anthropic.claude-code) 아이콘을 사용합니다. Antigravity는 [Google Antigravity](https://antigravity.google/press/) macOS 앱 아이콘을 사용합니다. 잔여량 막대는 각 제품 아이콘의 색상에 맞췄습니다. 각 제품명과 아이콘의 권리는 해당 권리자에게 있습니다.

## 배포

[Developer ID 서명, 공증 및 Sparkle 자동 업데이트 도입 방법](docs/distribution.md)을 확인하세요. 기본 빌드에는 공증이나 자동 업데이트가 적용되지 않습니다.

## 개발과 검증

Swift 6과 macOS 명령줄 도구가 필요합니다. 빌드에 외부 패키지는 필요하지 않습니다.

```sh
make test
make app
open "dist/Headroom.app"
```

- `make test`는 계정 선택과 최근 사용 판별, 한도 계산, 초기화, 잘못된 응답 및 설정, 연결과 복원, 세 에이전트의 로컬 통합 동작을 검증합니다. 임시 홈 폴더와 테스트용 CLI를 사용합니다.
- `".build/check" --live`는 테스트가 끝난 뒤 실제 OpenCodex에서 세 제공자의 계정 수와 활성 계정의 한도를 조회합니다.
- `make preview`는 예시 데이터를 사용해 라이트·다크 모드의 메뉴 팝업과 설정 창을 `.build`에 렌더링합니다. `".build/preview" --window-test`는 테스트 팝업에서 설정 버튼을 10회 클릭해 창 열기·닫기·재사용을 검사합니다. `--live`를 추가하면 실제 계정을 조회합니다. 이때 만든 화면 파일은 공유하지 마세요.
- `make app`은 현재 Mac의 아키텍처로 앱을 빌드하고 아이콘을 생성한 뒤 서명을 검증합니다. 실행 중인 앱은 종료한 뒤 다시 빌드하세요.

## 화면 예시

아래 수치는 테스트 데이터입니다.

![라이트 모드](docs/light.png) ![다크 모드](docs/dark.png)

![설정 창](docs/settings-light.png)
