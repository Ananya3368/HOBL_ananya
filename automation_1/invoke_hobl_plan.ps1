# ─────────────────────────────────────────────────────────────
# invoke_hobl_plan.ps1
# Purpose: Trigger the HOBL "hobl" plan on a given profile via the
#          server's RunPlan REST API.
# Usage:   .\invoke_hobl_plan.ps1
#          (edit the config block below for your server/profile)
# ─────────────────────────────────────────────────────────────

# --- config ---------------------------------------------------
$Server    = "http://localhost"    # HOBL dashboard server (HTTP, port 80)
$Profile   = "cadmus"                  # profile name (matches profile_templates\<name>.ini on server)
$Plan      = "mincp_workload.ps1"      # plan name including .ps1 extension (matches testplans\<name>.ps1)
$StudyType = "ABL"
# --------------------------------------------------------------

# Build the URL, URL-encoding each value so spaces/specials are safe
$query = @(
    "profile=$([uri]::EscapeDataString($Profile))"
    "plan=$([uri]::EscapeDataString($Plan))"
    "studyType=$([uri]::EscapeDataString($StudyType))"
) -join "&"

$uri = "$Server/plan/RunPlan?$query"
Write-Host "Calling: $uri"

try {
    $response = Invoke-WebRequest -Uri $uri `
                                  -UseBasicParsing `
                                  -UseDefaultCredentials `
                                  -TimeoutSec 30
    Write-Host "Status:  $($response.StatusCode) $($response.StatusDescription)"
    Write-Host "Body:    $($response.Content)"
}
catch {
    Write-Error "RunPlan call failed: $_"
    exit 1
}
