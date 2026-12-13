# Headroom 작업 지침

## 공개 전 검사

커밋 전에 변경 파일을 스테이징하고 `make security`를 실행한다. 문서에는 예시 데이터만 사용한다. 실제 계정 화면, 개인 경로, Tailnet 주소, 서명 키는 커밋하지 않는다.

## Tailnet 다운로드 링크

프로젝트 소유자의 Tailnet 환경에서 앱을 변경하거나 빌드해서 전달할 때는 최종 답변에 Tailnet 다운로드 링크를 포함한다. 문서만 변경했거나 공유 환경이 없거나 사용자가 공유를 원하지 않으면 생략한다. 공개 이슈나 PR에는 링크를 게시하지 않는다.

1. 변경 사항을 검증하고 `make app`으로 최신 앱을 빌드한다. 로컬 빌드는 `ditto -c -k --keepParent "dist/Headroom.app" "dist/Headroom-macOS-$(uname -m)-$(git rev-parse --short HEAD).zip"`으로 압축한다.
2. `share-file-over-tailnet` 스킬로 해당 ZIP 하나만 공유한다. Tailscale IP에만 바인딩한다. 기본 포트가 사용 중이면 기존 공유를 유지하고 빈 포트를 사용한다.
3. 공유 서버가 검증에 성공하면 MagicDNS URL로 ZIP을 내려받아 원본과 SHA-256 해시를 비교한다. MagicDNS가 해석되지 않을 때만 Tailscale IPv4 주소로 검증하고 그 이유를 알린다.
4. 검증한 전체 URL과 빌드 아키텍처, 서명 및 공증 여부를 안내한다. 공유 서버와 Tailscale 연결이 유지되는 동안에만 링크를 사용할 수 있다고 설명한다.
