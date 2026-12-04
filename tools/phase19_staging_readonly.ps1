# Existing staging session only. No login, refresh, mutation, or SQL execution.
# Supply environment variables through an approved local secret mechanism;
# never put credentials in command arguments, reports, or this repository.
param([string]$OutputPath = 'docs/phase19_staging_verification.json')
$ErrorActionPreference = 'Stop'
$required = @('MYISP_STAGING_URL', 'MYISP_STAGING_PUBLISHABLE_KEY',
  'MYISP_STAGING_ACCESS_TOKEN', 'MYISP_STAGING_EXPECTED_TENANT_ID')
$missing = @($required | Where-Object { -not [Environment]::GetEnvironmentVariable($_) })
$receipt = [ordered]@{
  checked_at_utc = [DateTime]::UtcNow.ToString('o')
  status = 'BLOCKED'
  scope = 'Authenticated staging GET observations only; no writes or token refresh'
  missing_environment_variables = $missing
  observations = @()
  financial_mutations = 'NOT EXECUTED'
  catalog_signatures_grants_rls = 'BLOCKED: requires authorized read-only catalog access'
  five_roles_two_tenants = 'BLOCKED: one session probe cannot establish the role/tenant matrix'
}
if ($missing.Count -eq 0) {
  $url = [Environment]::GetEnvironmentVariable('MYISP_STAGING_URL').TrimEnd('/')
  $endpoint = [uri]$url
  if ($endpoint.Scheme -ne 'https' -or -not $endpoint.Host.EndsWith('.supabase.co')) {
    throw 'Staging endpoint must be an explicitly supplied HTTPS Supabase project.'
  }
  $key = [Environment]::GetEnvironmentVariable('MYISP_STAGING_PUBLISHABLE_KEY')
  if (-not $key.StartsWith('sb_publishable_')) { throw 'Only a publishable API key is supported.' }
  Add-Type -AssemblyName System.Net.Http
  $handler = New-Object System.Net.Http.HttpClientHandler
  $handler.AllowAutoRedirect = $false
  $client = New-Object System.Net.Http.HttpClient($handler)
  $client.Timeout = [TimeSpan]::FromSeconds(20)
  $client.DefaultRequestHeaders.Add('apikey', $key)
  $client.DefaultRequestHeaders.Add('Authorization', 'Bearer ' + [Environment]::GetEnvironmentVariable('MYISP_STAGING_ACCESS_TOKEN'))
  try {
    # Verify the existing session's tenant before any finance query. Neither
    # token, user ID nor tenant ID is persisted. A mismatch stops the probe.
    $response = $client.GetAsync($url + '/rest/v1/rpc/tenant_context').GetAwaiter().GetResult()
    try {
      if (-not $response.IsSuccessStatusCode) { throw 'Session context unavailable' }
      $context = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
      if ($context.tenant_id -ne [Environment]::GetEnvironmentVariable('MYISP_STAGING_EXPECTED_TENANT_ID')) {
        throw 'Session tenant mismatch'
      }
    } finally { $response.Dispose() }
    $range = 'p_from=2026-10-01T00%3A00%3A00Z&p_to=2026-10-02T00%3A00%3A00Z&p_offset_minutes=360'
    $paths = @(
      'rpc/tenant_finance_context', 'rpc/tenant_finance_accounts?p_include_archived=false',
      'rpc/tenant_income_categories?p_include_archived=false', 'rpc/tenant_income_list?p_limit=1&p_offset=0',
      "rpc/tenant_pnl_report?$range", "rpc/tenant_reports_overview?$range&p_as_of=2026-10-01",
      "rpc/tenant_collection_report_page?$range&p_limit=1",
      'finance_accounts?select=id&limit=0', 'account_entries?select=id&limit=0',
      'income_categories?select=id&limit=0', 'incomes?select=id&limit=0'
    )
    $receipt.observations = @(foreach ($path in $paths) {
      try {
        $response = $client.GetAsync($url + '/rest/v1/' + $path).GetAwaiter().GetResult()
        try {
          $code = $null
          if (-not $response.IsSuccessStatusCode) {
            try {
              $parsed = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
              if ($parsed.code -match '^(PGRST[0-9]+|[0-9A-Z]{5})$') { $code = $parsed.code }
            } catch {}
          }
          [ordered]@{ path=$path; http_status=[int]$response.StatusCode; code=$code }
        } finally { $response.Dispose() }
      } catch { [ordered]@{path=$path; http_status=0; code='NETWORK_UNAVAILABLE'} }
    })
    $receipt.status = 'READ_ONLY_OBSERVATIONS_RECORDED_NOT_ACCEPTANCE'
  } catch {
    $receipt.status = 'BLOCKED_SESSION_OR_TENANT_CHECK'
  } finally { $client.Dispose(); $handler.Dispose() }
}
$receipt | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $OutputPath -Encoding UTF8
Write-Output $receipt.status
