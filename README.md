# SKANMerge

macOS 14 이상에서 실행하는 SwiftUI 앱입니다. iOS 프로젝트의 Info.plist를 열어 광고 서비스별 SKAdNetwork ID를 추가합니다.

## 사용하기

텍스트 병합 창은 기존 출력 규칙에 따라 접미사 앞의 영숫자가 10자가 아닌 ID도 결과에 포함합니다. 경고에 포인터를 올리면 해당 ID 목록을 볼 수 있습니다. 카탈로그 등록과 자동 수집은 10자 규격만 허용합니다.

1. `SKANMerge.xcodeproj`를 Xcode에서 열고 SKANMerge 스킴을 실행합니다.
2. 왼쪽에서 Info.plist 파일을 추가합니다. 파일마다 별도 탭과 선택 상태를 유지합니다.
3. 데이터 관리에서 검증된 `catalog.json`을 가져오거나 업체별 공식 목록을 검토하고 등록합니다.
4. 오른쪽에서 미디에이션과 실제 사용하는 광고 네트워크를 선택합니다.
5. 중앙 변경사항을 검토한 뒤 저장합니다. 하단 로그에서 병합과 저장 결과를 확인합니다.

변경사항 보기에서 화살표로 새 ID 사이를 이동합니다. 줄 번호와 변경 표시는 선택한 텍스트에 포함되지 않습니다. 결과 복사는 제거 표시가 없는 전체 XML을 복사합니다. 콘솔 상단 손잡이를 드래그하면 높이를 조절할 수 있습니다.

미디에이션: AdMob Mediation, MAX, LevelPlay, FairBid, TopOn.
광고 네트워크: Google AdMob, AppLovin, Unity Ads, Pangle, Mintegral, Meta Audience Network.
미검증 항목은 체크할 수 없습니다. 미디에이션 선택은 모든 네트워크를 자동 선택하지 않습니다. 각 플랫폼 기본 목록은 별도로 검토·등록해야 합니다.

텍스트 병합 및 신규 ID는 소문자로 정규화하고 기존 ID는 대소문자 구분 없이 비교합니다. 기존 plist 값, SKAdNetwork 중복 항목과 추가 키를 보존합니다. 변경하지 않은 파일은 원본 바이트를 유지합니다. 수정 파일은 재직렬화하므로 XML 주석과 공백은 유지되지 않을 수 있으며 바이너리 형식은 유지됩니다. 다른 앱에서 파일이 수정되면 저장을 거부합니다. 저장 완료 후에는 해당 내용을 새 원본으로 확정하고 체크 상태를 초기화합니다.

## GitHub 데이터 동기화

기본 저장소는 `swift-man/SKAdnetworkMerge`입니다. 앱 시작 및 동기화 버튼에서 기본 브랜치의 `catalog.json`을 읽습니다. 현재 공개 저장소 읽기를 지원하며 인증 토큰을 앱에 포함하지 않습니다. 실패하면 마지막 검증 캐시를 유지합니다. 저장소가 비어 있으면 404 오류가 표시됩니다.

데이터 관리에서 내보낸 `catalog.json`을 저장소 루트에 게시하면 앱에서 동기화할 수 있습니다. 스키마는 다음과 같습니다. 아래 ID는 형식 설명용 예시이며 완전한 업체 목록이 아닙니다.

```json
{
  "schemaVersion": 1,
  "version": "2026-09-10T00:00:00Z",
  "entries": [{
    "id": "admob",
    "sourceURL": "https://developers.google.com/admob/ios/quick-start",
    "verifiedAt": "2026-09-10T00:00:00Z",
    "identifiers": ["cstr6suwn9.skadnetwork"]
  }]
}
```

원격 목록이 비어 있으면 로컬 검증 목록을 유지합니다. 직접 등록하거나 가져온 항목은 원격에 동일한 항목이 게시될 때까지 우선 적용합니다. 이전 버전 캐시도 최초 전환 시 로컬 항목으로 보호합니다. 파일 가져오기는 현재 목록을 교체합니다. 미게시 항목이 변경되거나 삭제되면 업체별 내역을 확인한 뒤 취소, 현재 목록 내보내기 또는 교체를 선택합니다. 내보내기를 선택하면 가져오기는 취소됩니다. 로컬에서 새 목록을 검토했다면 먼저 내보내고 저장소에 반영하세요. 원격 동기화는 열려 있는 plist 파일을 저장하지 않습니다.

## 공식 목록 수집

```sh
python3 scripts/collect_catalog.py
python3 -m unittest discover -s scripts -p 'test_*.py'
```

AdMob 문서의 SKAdNetwork 코드 블록, AppLovin JSON, Unity Ads JSON을 수집합니다. 실제 수집한 후보는 `candidates/`에 있으며 앱에도 검토 자료로 포함됩니다. Pangle, Mintegral, Meta 및 미디에이션 기본 목록은 현재 공식 문서를 통해 수동 검토·등록합니다. 수집 실패나 빈 응답은 기존 목록을 덮어쓰지 않습니다.

먼저 후보 원문, 현재 catalog.json 대비 추가·삭제 ID 및 SHA256을 함께 출력합니다. 추가·삭제 ID와 출처를 확인한 뒤 검토할 때 표시된 SHA256을 승인 명령의 마지막 인자로 넣습니다. SHA256은 후보 파일과 해당 업체의 기존 검증 항목을 함께 확인합니다. 둘 중 하나라도 바뀌면 승인이 중단되므로 다시 검토합니다. 다른 업체만 바뀐 경우에는 다시 검토할 필요가 없습니다.

```sh
python3 scripts/collect_catalog.py --review applovin
python3 scripts/collect_catalog.py --approve applovin REVIEWED_SHA256
```

이 명령은 catalog.json과 업체명 기반 vendors 문서를 갱신합니다. 변경사항을 PR에 포함하고 검토 후 머지해야 앱이 가져갑니다. `.github/workflows/collect-catalog.yml`은 하루 한 번 또는 수동으로 후보를 수집해 Ready PR을 생성합니다. 기존 후보 브랜치가 있으면 중복 PR을 만들지 않습니다. 머지 후 브랜치를 삭제하세요. 워크플로가 실제로 동작하려면 저장소에 게시하고 Actions의 PR 생성 권한을 허용해야 합니다.

## 검증

```sh
xcodebuild -project SKANMerge.xcodeproj -scheme SKANMerge -destination 'platform=macOS' -derivedDataPath DerivedDataWorkspace CODE_SIGNING_ALLOWED=NO test
```

plist 보존, 공통 ID, 체크 해제, 바이너리 형식, 카탈로그 검증 및 캐시를 테스트합니다.
