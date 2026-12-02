<#
.SYNOPSIS
    Ekstrak daftar endpoint (path) + Method unik dari Postman Collection JSON.

.DESCRIPTION
    Mengambil request.url.path & request.method dari collection, lalu menampilkan
    dalam format: /path/endpoint || METHOD tanpa duplikat.
    - {{base_url}} dan query string tidak ikut.
    - Segmen path berupa variabel ({{id}}, {{no_rm}}, dst.) dibuang, tetapi
      garis miring di akhir dipertahankan (contoh: /get-by-id/).
    Dikelompokkan per kategori (top-level item) dengan baris kosong pemisah.

.PARAMETER Path
    Path file Postman collection (.json).

.PARAMETER OutputPath
    (Opsional) Path file output .txt. Jika tidak diisi, hasil tampil ke console.

.EXAMPLE
    .\extract-endpoints.ps1 -Path .\be.json

.EXAMPLE
    .\extract-endpoints.ps1 -Path .\be.json -OutputPath .\endpoints.txt
#>

param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Path,

    [Parameter(Position = 1)]
    [string]$OutputPath
)

# --- Validasi file ---
if (-not (Test-Path -LiteralPath $Path)) {
    throw "File tidak ditemukan: $Path"
}

# --- Load JSON ---
$json = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
if (-not $json -or -not $json.item) {
    throw "File bukan Postman Collection yang valid (tidak ada 'item')."
}

$results = New-Object System.Collections.Generic.List[object]

# --- Bangun path bersih dari request.url ---
function Get-CleanPath {
    param($url)

    $segments = @()

    if ($url -is [string]) {
        # Format url berupa string biasa
        $p = $url -replace '^\{\{[^}]+\}\}', ''   # hapus {{base_url}} di depan
        $p = $p -replace '^https?://[^/]+', ''    # hapus scheme+host
        $p = ($p -split '\?')[0]                  # hapus query string
        $segments = $p -split '/' | Where-Object { $_ -ne '' }
    }
    elseif ($url.PSObject.Properties.Name -contains 'path' -and $url.path) {
        $segments = @($url.path)
    }
    elseif ($url.raw) {
        $p = $url.raw -replace '^\{\{[^}]+\}\}', ''
        $p = $p -replace '^https?://[^/]+', ''
        $p = ($p -split '\?')[0]
        $segments = $p -split '/' | Where-Object { $_ -ne '' }
    }
    else {
        return $null
    }

    if ($segments.Count -eq 0) { return $null }

    # Segmen terakhir berupa variabel {{...}} atau :param -> pertahankan "/" di akhir
    $last        = [string]$segments[-1]
    $trailingVar = ($last -match '^\{\{.*\}\}$') -or ($last -match '^:')

    # Buang semua segmen variabel
    $clean = $segments | Where-Object { $_ -notmatch '^\{\{.*\}\}$' -and $_ -notmatch '^:' }

    $result = '/' + ($clean -join '/')
    if ($trailingVar) { $result += '/' }
    return $result
}

# --- Traversal rekursif ---
function Walk-Items {
    param($items, [string]$category)

    foreach ($item in $items) {
        if ($item.PSObject.Properties.Name -contains 'request' -and $item.request) {
            $p      = Get-CleanPath -url $item.request.url
            $method = $item.request.method
            if ($p) {
                $results.Add([PSCustomObject]@{
                    Category = $category
                    Url      = $p
                    Method   = $method
                })
            }
        }

        if ($item.PSObject.Properties.Name -contains 'item' -and $item.item) {
            $cat = if ($category) { $category } else { $item.name }
            Walk-Items -items $item.item -category $cat
        }
    }
}

foreach ($topItem in $json.item) {
    if ($topItem.PSObject.Properties.Name -contains 'item' -and $topItem.item) {
        Walk-Items -items $topItem.item -category $topItem.name
    }
    elseif ($topItem.PSObject.Properties.Name -contains 'request' -and $topItem.request) {
        $p = Get-CleanPath -url $topItem.request.url
        if ($p) {
            $results.Add([PSCustomObject]@{
                Category = ""
                Url      = $p
                Method   = $topItem.request.method
            })
        }
    }
}

# --- Deduplikasi (preserve order kemunculan pertama) ---
$seen   = @{}
$unique = foreach ($r in $results) {
    $key = "$($r.Url)|$($r.Method)"
    if (-not $seen.ContainsKey($key)) {
        $seen[$key] = $true
        $r
    }
}

# --- Bangun output (baris kosong sebagai pemisah antar kategori) ---
$outputLines     = New-Object System.Collections.Generic.List[string]
$currentCategory = $null
$firstItem       = $true

foreach ($r in $unique) {
    if (-not $firstItem -and $r.Category -ne $currentCategory) {
        $outputLines.Add("")
    }
    $outputLines.Add("$($r.Url) || $($r.Method)")
    $currentCategory = $r.Category
    $firstItem       = $false
}

# --- Output ---
if ($OutputPath) {
    $outputLines | Set-Content -LiteralPath $OutputPath -Encoding UTF8
    Write-Host "OK: $($outputLines.Count) baris ditulis ke $OutputPath" -ForegroundColor Green
}
else {
    $outputLines | ForEach-Object { Write-Output $_ }
}
