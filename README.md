# CheDuk · 체둑

> 체스·장기에서 영감을 받아 **육각형 타일** 위에서 겨루는 2인용 추상전략 보드게임과, 그 Flutter 구현입니다.

![CheDuk 초기 배치](imgs/CheDuk_Basic.png)

---

## 체둑이란?

체둑은 가로 9 × 세로 8칸의 정육각형 판에서 레드팀과 블루팀이 겨루는 게임입니다. 가장 큰 특징은 **두 가지 승리 조건이 공존한다**는 점입니다.

| 승리 루트 | 조건 |
| --- | --- |
| 🕵️ **첩자 정보 루트** | 첩자(Spy)로 상대 `영역(Territory)`에서 정보를 **5회** 취득 |
| 👑 **수반 포획 루트** | 상대 수반(Chief)을 포획 (체크·체크메이트 개념 없이, 잡으면 즉시 승리) |

게임의 중심은 **대사관(Embassy)** 과 **영역** 시스템입니다. 각 플레이어는 게임 시작 전 상대 몰래 대사의 시작 칸을 골라 대사관을 세우고, 그 칸에서 그은 두 반직선과 판의 경계가 이루는 쐐기 모양 공간이 자기 영역이 됩니다. 영역은 수반이 움직일 수 있는 범위이자 상대 첩자가 정보를 빼내 가는 무대이므로, 대사관 위치 선택이 곧 공격과 수비의 균형을 정하는 첫 번째 전략입니다.

### 기물 (진영당 6종, 첩자 수에 따라 8~11개)

| 기물 | 이동 / 특징 |
| --- | --- |
| <img src="imgs/Red/Chief.png" width="36"> **수반** (Chief) | 인접 6방향 1칸. 자기 영역(경계 포함) 안에서만 이동. 포획되면 패배 |
| <img src="imgs/Red/Diplomat.png" width="36"> **외교관** (Diplomat) ×2 | 6방향 직선으로 장애물 전까지 무제한 이동 |
| <img src="imgs/Red/Envoy.png" width="36"> **특사** (Envoy) | 장기의 포(砲)처럼 기물 하나(`다리`)를 반드시 넘어 이동·공격. 특사는 다리로 쓰거나 잡을 수 없음 |
| <img src="imgs/Red/Ambassador.png" width="36"> **대사** (Ambassador) | 1칸 이동 후 60° 꺾어 1칸 더(중간 기물을 뛰어넘음). 시작 칸이 대사관. 포획돼도 비점령·빈 대사관에서 부활 |
| <img src="imgs/Red/Guard.png" width="36"> **경호원** (Guard) ×2 | 직선 1~2칸. 인접한 상대 첩자는 일반 정보 취득 불가 |
| <img src="imgs/Red/Spy.png" width="36"> **첩자** (Spy) ×1~4 | 진영별로 정해진 4방향 1칸. 정보 취득, 대사관 점령(최초 1회 정보 +1), 귀환 담당. 포획돼도 송환 가능(위치는 상대가 지정) |

### 진행 순서

1. **초기 배치** – 수반·외교관·특사·경호원은 정해진 칸에서 시작합니다.
2. **대사 배치** – 양측이 비공개로 숫자가 적힌 자기 색 칸(23곳) 중 하나에 대사를 놓습니다. 기준점에 더 가까운 쪽이 선후공을 고르며, 동률이면 무작위로 뽑힌 쪽이 고릅니다.
3. **첩자 배치** – 후공부터 번갈아 자기 영역에 첩자를 놓습니다. 첩자 수는 영역이 10칸 이하면 2개, 11~19칸이면 3개, 20칸 이상이면 4개이고, 빈칸이 모자라면 빈칸 수만큼 줄어듭니다.
4. **본 게임** – 한 턴에 기물 하나로 *이동/공격* 또는 *특수 행동*(정보 취득·귀환·송환·부활) 중 하나를 합니다.
5. **종료** – 정보 5회 또는 수반 포획으로 즉시 승리. 합법 행동이 없으면 자동 패스, 같은 상황 3회 반복은 강제 무승부, 양측 합의 시 무승부.

전체 규칙은 **[docs/CheDuk_Rulebook.md](docs/CheDuk_Rulebook.md)** 에 있습니다.

---

## 구현 현황

같은 화면을 넘겨 가며 두는 **로컬 2인 플레이가 처음부터 끝까지 동작**하고, 밸런스 분석용 **자동 대국 시뮬레이터**가 함께 들어 있습니다.

### ✅ 구현됨

**규칙 엔진** (`lib/game/`, Flutter 비의존 순수 Dart)
- [x] 육각 축 좌표계(pointy-top), 6방향, 9×8 판 유효 칸, `A1`~`I8` 칸 표기
- [x] 불변(immutable) `GameState` 스냅샷 – UI가 상태를 직접 바꿀 수 없음
- [x] 준비 단계: 비공개 대사관 선택 → 거리 비교로 선후공 선택권 결정(동률 시 무작위) → 선후공 선택 → 첩자 교대 배치
- [x] 기물 6종 이동·포획 규칙 (특사 다리/특사 제한, 대사 도약, 진영별 첩자 방향, 수반 영역 제한)
- [x] 영역 판정, 대사관 점령/해제, 최초 점령 시 정보 +1
- [x] 일반 정보 취득과 경호원 방해, 정보 취득 직후 귀환 권한(다음 자기 턴 한정)
- [x] 첩자 송환(상대가 위치 지정), 대사 부활
- [x] 승리(정보 5회·수반 포획), 자동 패스, 3회 동형 반복 무승부, 합의 무승부
- [x] 반복 판정 정규화: 같은 진영·같은 종류 기물은 개체를 구별하지 않고, 귀환 권한까지 비교
- [x] `CheDukGame.fromState`(임의 국면에서 시작), `fork`(탐색용 분기)

**화면** (`lib/ui/`)
- [x] 반응형 육각 보드 렌더링, 이동 가능 칸 하이라이트 (320px 폭까지 대응)
- [x] 상대가 보지 못하도록 하는 비공개 대사관 선택 화면
- [x] 행동 패널: 정보 취득·귀환·송환·부활 버튼, 정보 진행도 표시
- [x] 게임 기록(최근/전체), 무승부 제안, 재시작, 기물별 도움말

**자동 대국 시뮬레이터** (`lib/simulation/`, `tool/simulate.dart`)
- [x] 6가지 봇 성향: 무작위, 균형형, 포획·수반 압박형, 첩보 집중형, 방어·첩보 차단형, 기회주의형
- [x] 깊이 1~2의 빔 탐색 기반 평가 함수(가중치 JSON으로 커스텀 가능)
- [x] 실험 모드: `matchup`, `embassy`(23×23 대사관 전수), `spies`(첩자 배치 전략 4종), `suite`, `duel`
- [x] 색상 교환 대국(규칙이 대칭이므로 첫 판의 거울상으로 도출), 시드 고정 재현, 멀티 워커 병렬 실행
- [x] 결과물: 오프라인 `report.html`(승률·히트맵·대국 재생), CSV, JSON/JSONL, 개별 대국 트레이스
- [x] 턴 상한 미종료 대국은 무승부와 따로 집계

**테스트** (`test/`, 49개 케이스 · `flutter analyze` 이슈 0건, 전체 통과)
- [x] 규칙 엔진: 판·준비, 이동·포획, 정보·귀환, 대사관·부활, 반복·자동 패스
- [x] 화면 흐름: 준비 → 이동, 합의 무승부, 재시작, 320px 화면
- [x] 시뮬레이터 동작 검증

### 🚧 아직 없음

- [ ] 저장 / 불러오기 (현재는 실행 중인 세션에서만 진행)
- [ ] 게임 화면에서 AI와 대전 (봇은 시뮬레이터에서만 사용)
- [ ] 온라인 대전

---

## 실행

Flutter SDK(stable, Dart `^3.13.1`)가 필요합니다.

```sh
flutter pub get
flutter run -d chrome      # 웹
flutter run                # 연결된 Android / iOS 기기
flutter build web          # 배포용 빌드 → build/web/
```

## 검증

```sh
flutter analyze
flutter test
```

화면 테스트를 실행하면 시각 검토용 보드 이미지가 `build/qa/cheduk-playing.png`로 생성됩니다.

## 자동 대국과 밸런스 분석

```sh
# 성향 리그전 + 대사관 23×23 전수 + 첩자 전략 리그전을 한 번에
dart run tool/simulate.dart --mode suite --repeats 3 --workers 4 --out build/simulation/initial

# 특정 국면 1:1 재현
dart run tool/simulate.dart --mode duel --red-embassy F4 --blue-embassy D5 \
  --red-spies G4,F3,D1,E2 --blue-spies C5,D6,E8,E7

# 저장된 결과에서 한 판 다시 보기 / 보고서 재생성
dart run tool/simulate.dart --replay build/simulation/initial --game <ID>
dart run tool/simulate.dart --analyze build/simulation/initial
```

전체 옵션은 `dart run tool/simulate.dart --help`로 확인할 수 있습니다. 성향 가중치 예시는 [tool/profiles.example.json](tool/profiles.example.json)에 있습니다.

---

## 프로젝트 구조

```
cheduk/
├── lib/
│   ├── main.dart              # 앱 진입점, 테마
│   ├── game/
│   │   ├── hex.dart           # 육각 좌표·방향·판 칸
│   │   ├── model.dart         # 팀·기물·대사관·GameState 등 데이터 모델
│   │   └── engine.dart        # 규칙 엔진 (CheDukGame)
│   ├── ui/
│   │   ├── game_screen.dart   # 단계별 화면, 행동 패널, 기록·도움말
│   │   └── hex_board.dart     # 육각 보드 위젯
│   └── simulation/            # 봇, 성향, 실험 계획, 실행기, 분석, 보고서
├── tool/
│   ├── simulate.dart          # 시뮬레이터 CLI
│   ├── simulation_report.html # report.html 템플릿
│   └── profiles.example.json  # 커스텀 성향 예시
├── test/                      # 엔진·화면·시뮬레이터 테스트
├── docs/CheDuk_Rulebook.md    # 규칙서
├── imgs/                      # 판·기물·규칙 도해 이미지
└── android/ ios/ web/         # 플랫폼 프로젝트
```

## 라이선스

[MIT](LICENSE)
