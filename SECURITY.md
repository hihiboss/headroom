# 보안

## 비공개 제보

보안 문제는 저장소의 **Security → Report a vulnerability**에서 비공개로 알려 주세요. 버튼이 보이지 않으면 공개 이슈에는 비공개 연락 방법만 요청하세요.

사용한 Headroom 버전, macOS 버전, 영향과 재현 조건을 적어 주세요. 토큰, 계정 정보, 설정 파일, 실제 사용량 화면은 첨부하지 마세요.

## 변경 사항 검사

[Gitleaks](https://github.com/gitleaks/gitleaks) 8.30.1 이상과 Python 3을 설치하세요. 변경 파일을 스테이징한 뒤 `make security`를 실행하면 Git 이력과 스테이징된 변경에서 비밀 정보를 찾고 업데이트 서명 설정을 검사합니다.

커밋 전에 자동으로 검사하려면 기본 Git 훅 경로를 사용하는 저장소에서 다음 명령을 실행하세요. 기존 훅은 덮어쓰지 않습니다.

```sh
hook="$(git rev-parse --git-path hooks/pre-commit)"
test ! -e "$hook" && install -m 755 "Scripts/pre-commit" "$hook"
```

GitHub Actions는 푸시와 PR마다 보안 검사와 macOS 테스트를 실행합니다. Dependabot은 Swift 패키지와 GitHub Actions의 새 버전을 매주 확인합니다.

키나 토큰을 푸시했다면 즉시 폐기하고 재발급하세요. 파일을 삭제해도 이전 커밋에 정보가 남습니다.
