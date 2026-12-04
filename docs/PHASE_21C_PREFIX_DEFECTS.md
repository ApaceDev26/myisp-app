# Phase 21C pre-fix reproduction matrix

Baseline main / 0b56a1943823af0ad5a8d7ff9d3d116f68baa90d; existing Phase 18–21B changes preserved.

| Defect | Reproduction before fix | Required behavior |
|---|---|---|
| Storage overflow | Income/expense 10000000000.00 passes client upper bound; numeric(12,2) cannot store it | Reject above 9999999999.99 |
| Silent rounding | Income/expense/account 1.005 becomes rounded integer cents | Reject excess fractional digits |
| Text normalization | num.tryParse accepts exponent 1e2; invalid account text falls back to 0 | Preserve raw text for exact validation; reject unsupported formats |
| Payment rounding | centsOf multiplies double and rounds despite correct upper bound | Exact decimal cents; reject excess scale |
| Income page ties | Two rows share received_at and created_at across offset boundary; SQL has no unique tie-breaker | Server must order by id too; cannot fix global order by client page sorting |

No SQL or hosted reproduction is executed. Source-based reproduction and synthetic local tests only.
