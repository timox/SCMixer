param(
    [Parameter(Mandatory)][string]$Reference,
    [Parameter(Mandatory)][string]$Candidate,
    [ValidateRange(0,100)][double]$ThresholdPercent = 0.1
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
function Get-Pixels([Drawing.Bitmap]$Bitmap) {
    $rect = [Drawing.Rectangle]::new(0, 0, $Bitmap.Width, $Bitmap.Height)
    $data = $Bitmap.LockBits($rect, [Drawing.Imaging.ImageLockMode]::ReadOnly, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
        $pixels = [int[]]::new($Bitmap.Width * $Bitmap.Height)
        for ($row = 0; $row -lt $Bitmap.Height; $row++) {
            $ptr = [IntPtr]::Add($data.Scan0, $row * $data.Stride)
            [Runtime.InteropServices.Marshal]::Copy($ptr, $pixels, $row * $Bitmap.Width, $Bitmap.Width)
        }
        return ,$pixels
    } finally { $Bitmap.UnlockBits($data) }
}
Add-Type 'public static class PixelDifference { public static long Count(int[] a, int[] b) { long count=0; for(int i=0;i<a.Length;i++) if(a[i]!=b[i]) count++; return count; } }'
function Get-CaptureNames([string]$Directory) {
    $path = (Resolve-Path -LiteralPath $Directory).Path
    Get-ChildItem -LiteralPath $path -File -Filter '*.png' -Recurse | ForEach-Object { [IO.Path]::GetRelativePath($path, $_.FullName) }
}
$expected = @(Get-CaptureNames $Reference)
if (!$expected.Count) { throw 'Référence vide.' }
$names = @($expected; Get-CaptureNames $Candidate) | Sort-Object -Unique
$failed = $false
foreach ($name in $names) {
    $left = Join-Path $Reference $name
    $right = Join-Path $Candidate $name
    if (!(Test-Path -LiteralPath $left) -or !(Test-Path -LiteralPath $right)) {
        Write-Output "$name — capture absente de l’une des séries"
        $failed = $true
        continue
    }
    $a = [Drawing.Bitmap]::new($left)
    try {
        $b = [Drawing.Bitmap]::new($right)
        try {
            if ($a.Size -ne $b.Size) {
                Write-Output "$name — dimensions différentes"
                $failed = $true
                continue
            }
            $count = [PixelDifference]::Count((Get-Pixels $a), (Get-Pixels $b))
            $percent = 100.0 * $count / ($a.Width * $a.Height)
            if ($percent -gt $ThresholdPercent) {
                Write-Output ("{0} — {1} pixels ({2:F4} %)" -f $name, $count, $percent)
                $failed = $true
            }
        } finally { $b.Dispose() }
    } finally { $a.Dispose() }
}
if ($failed) { exit 1 }
Write-Output "$($expected.Count) capture(s) conformes au seuil de $ThresholdPercent %."
