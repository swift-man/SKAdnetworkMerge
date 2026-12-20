공식 출처에서 수집한 SKAdNetwork 목록 후보입니다. 앱에 배포되는 catalog.json은 자동으로 변경하지 않습니다.

`python3 scripts/collect_catalog.py --review SOURCE_ID`로 추가·삭제 ID와 출처를 검토하세요. 그때 표시된 SHA256을 사용해 `python3 scripts/collect_catalog.py --approve SOURCE_ID REVIEWED_SHA256`로 승인하세요. 후보 또는 해당 업체의 기존 검증 항목이 변경되면 다시 검토하세요. 생성된 catalog.json 및 vendors 문서를 이 PR에 포함하고 검토 후 머지하고 브랜치를 삭제하세요.

기존 검증 목록에서 사라진 ID가 실제로 제거된 것인지, 문서 파싱 실패인지 확인하세요.
