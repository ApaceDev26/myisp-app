# Public-key-only probe. Never logs response bodies, credentials or row data.
# GET allowlist contains only SQL STABLE read RPCs; no mutation RPC is invoked.
param([string]$OutputPath = 'docs/phase18_hosted_probe.json')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Net.Http
$config = Get-Content (Join-Path $PSScriptRoot '../config/supabase.public.json') -Raw | ConvertFrom-Json
$client = New-Object System.Net.Http.HttpClient
$client.Timeout = [TimeSpan]::FromSeconds(20)
$client.DefaultRequestHeaders.Add('apikey', $config.SUPABASE_PUBLISHABLE_KEY)
$range = 'p_from=2026-10-01T00%3A00%3A00Z&p_to=2026-10-02T00%3A00%3A00Z&p_offset_minutes=360'
$paths = @(
    '/auth/v1/health', '/rest/v1/',
    '/rest/v1/rpc/tenant_finance_context',
    '/rest/v1/rpc/tenant_finance_accounts?p_include_archived=false',
    '/rest/v1/rpc/tenant_income_categories?p_include_archived=false',
    '/rest/v1/rpc/tenant_income_list?p_limit=1&p_offset=0',
    "/rest/v1/rpc/tenant_pnl_report?$range",
    "/rest/v1/rpc/tenant_reports_overview?$range&p_as_of=2026-10-01",
    "/rest/v1/rpc/tenant_collection_report_page?$range&p_limit=1",
    '/rest/v1/finance_accounts?select=id&limit=0',
    '/rest/v1/account_entries?select=id&limit=0',
    '/rest/v1/income_categories?select=id&limit=0',
    '/rest/v1/incomes?select=id&limit=0'
)
try {
    $results = foreach ($path in $paths) {
        try {
            $response = $client.GetAsync($config.SUPABASE_URL.TrimEnd('/') + $path).GetAwaiter().GetResult()
            try {
                $body = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
                $parsed = $null
                try { $parsed = ConvertFrom-Json -InputObject $body } catch {}
                $code = $null
                if ($parsed.code -match '^(PGRST[0-9]+|[0-9A-Z]{5})$') { $code = $parsed.code }
                [pscustomobject]@{ path=$path; http_status=[int]$response.StatusCode; code=$code }
            } finally { $response.Dispose() }
        } catch {
            [pscustomobject]@{ path=$path; http_status=0; code='NETWORK_UNAVAILABLE' }
        }
    }
    $receipt = [ordered]@{
        checked_at_utc=[DateTime]::UtcNow.ToString('o')
        project_host=([uri]$config.SUPABASE_URL).Host
        identity='anonymous with configured publishable key'
        method='GET only; no login, mutation, schema changes or response bodies retained'
        interpretation='404/PGRST202 is absent or invisible in this role schema cache; not proof of missing migration. Authenticated role and tenant verification remains UNVERIFIED.'
        results=@($results)
    }
    $receipt | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $OutputPath -Encoding UTF8
    $results | Format-Table -AutoSize
} finally { $client.Dispose() }
