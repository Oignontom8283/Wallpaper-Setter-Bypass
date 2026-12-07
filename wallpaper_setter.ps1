param(
    [string]$Path,
    [ValidateSet("COM", "SPI", "Registry")]
    [string]$Method = "COM",
    [string]$Monitor    = "primary",   # COM only : primary | all | current | 0,1,2...
    [ValidateSet("Center","Tile","Stretch","Fit","Fill","Span")]
    [string]$Position   = "Fill",      # COM only
    [string]$BgColor    = "Black",     # COM only
    [ValidateSet("tile", "fullscreen")]
    [string]$DisplayMode = "fullscreen", # SPI + Registry
    [switch]$Stretch,                  # SPI only
    [switch]$Spanned,                  # SPI only
    [switch]$Help
)

# ==============================================================================
#  GLOBAL CONSTANTS
# ==============================================================================

$AppName = "Wallpaper Setter Bypass (WSB)"

# ==============================================================================
#  BOOTSTRAP
# ==============================================================================

# ── Startup banner ────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "  $AppName" -ForegroundColor Cyan
Write-Host "  ──────────────────────────────────────────────────────" -ForegroundColor DarkCyan
Write-Host "  Free & open-source software — use it, share it, fork it." -ForegroundColor White
Write-Host "  Source code & documentation:" -ForegroundColor Gray
Write-Host "  https://github.com/Oignontom8283/Wallpaper-Setter-Bypass" -ForegroundColor Blue
Write-Host "  ──────────────────────────────────────────────────────" -ForegroundColor DarkCyan
Write-Host ""

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# ── Native interop ─────────────────────────────────────────────────────────────
# Guard: only compile once per session.
if (-not ([System.Management.Automation.PSTypeName]'WallpaperCOM').Type) {
    Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

[StructLayout(LayoutKind.Sequential)]
public struct RECT {
    public int Left;
    public int Top;
    public int Right;
    public int Bottom;
}

[ComImport]
[Guid("B92B56A9-8B55-4E14-9A89-0199BBB6F93B")]
[InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IDesktopWallpaper {
    void SetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string monitorID,
                      [MarshalAs(UnmanagedType.LPWStr)] string wallpaper);
    [return: MarshalAs(UnmanagedType.LPWStr)]
    string GetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string monitorID);
    [return: MarshalAs(UnmanagedType.LPWStr)]
    string GetMonitorDevicePathAt(uint monitorIndex);
    uint GetMonitorDevicePathCount();
    void GetMonitorRECT([MarshalAs(UnmanagedType.LPWStr)] string monitorID,
                        out RECT displayRect);
    void SetBackgroundColor(uint color);
    uint GetBackgroundColor();
    void SetPosition(uint position);
    uint GetPosition();
    void SetSlideshow(IntPtr items);
    IntPtr GetSlideshow();
    void SetSlideshowOptions(uint options, uint slideshowTick);
    void GetSlideshowOptions(out uint options, out uint slideshowTick);
    void AdvanceSlideshow([MarshalAs(UnmanagedType.LPWStr)] string monitorID,
                          uint direction);
    uint GetStatus();
    void Enable(bool enable);
}

[ComImport]
[Guid("C2CF3110-460E-4fc1-B9D0-8A1C0C9CC4BD")]
public class DesktopWallpaperCOM { }

// COM-only helpers — used exclusively by the COM method
public static class WallpaperCOM {
    private static IDesktopWallpaper GetCOM() {
        return (IDesktopWallpaper)new DesktopWallpaperCOM();
    }

    // devPath = null applies the wallpaper to every monitor
    public static void SetWallpaper(string devPath, string path, uint position) {
        IDesktopWallpaper dw = GetCOM();
        dw.SetPosition(position);
        dw.SetWallpaper(devPath, path);
    }

    public static void SetBackgroundColor(uint color) {
        IDesktopWallpaper dw = GetCOM();
        dw.SetBackgroundColor(color);
    }

    public static uint GetBackgroundColor() {
        IDesktopWallpaper dw = GetCOM();
        return dw.GetBackgroundColor();
    }

    public static string GetMonitorDevPath(int left, int top) {
        IDesktopWallpaper dw = GetCOM();
        uint n = dw.GetMonitorDevicePathCount();
        for (uint i = 0; i < n; i++) {
            string dev = dw.GetMonitorDevicePathAt(i);
            RECT r;
            dw.GetMonitorRECT(dev, out r);
            if (r.Left == left && r.Top == top) { return dev; }
        }
        return null;
    }
}

// Display enumeration — used only to label monitors in the GUI
public static class DisplayDevices {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]  public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern bool EnumDisplayDevices(string device, uint index,
                                                  ref DISPLAY_DEVICE dd, uint flags);

    private const uint EDD_GET_DEVICE_INTERFACE_NAME = 1;

    // Returns the PnP instance IDs (e.g. DISPLAY\ABC1234\5&1a2b&0&UID4352) of the
    // monitors attached to a display adapter such as \\.\DISPLAY1.
    public static string[] GetMonitorInstanceIds(string adapter) {
        var ids = new System.Collections.Generic.List<string>();
        var dd = new DISPLAY_DEVICE();
        dd.cb = Marshal.SizeOf(dd);
        for (uint i = 0; EnumDisplayDevices(adapter, i, ref dd, EDD_GET_DEVICE_INTERFACE_NAME); i++) {
            // \\?\DISPLAY#ABC1234#5&1a2b&0&UID4352#{guid} -> DISPLAY\ABC1234\5&1a2b&0&UID4352
            string[] parts = dd.DeviceID.Split('#');
            if (parts.Length >= 3) { ids.Add("DISPLAY\\" + parts[1] + "\\" + parts[2]); }
            dd.cb = Marshal.SizeOf(dd);
        }
        return ids.ToArray();
    }
}

// SPI-only helper — used exclusively by the SPI method
public static class WallpaperSPI {
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool SystemParametersInfo(int uAction, int uParam,
                                                   string lpvParam, int fuWinIni);
    public static bool Refresh(string path) {
        return SystemParametersInfo(20, 0, path, 3);
    }
}

// Registry-only helper — used exclusively by the Registry method
public static class WallpaperRegistry {
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool SystemParametersInfo(int uAction, int uParam,
                                                   string lpvParam, int fuWinIni);
    public static bool Refresh(string path) {
        return SystemParametersInfo(20, 0, path, 3);
    }
}
'@
} # end guard

# ==============================================================================
#  UTILITIES
# ==============================================================================

function Write-Log {
    param([string]$Level, [string]$Message)
    $colors = @{ INFO='Cyan'; SUCCESS='Green'; WARNING='DarkYellow'; ERROR='Red'; DEBUG='Yellow' }
    $color = if ($colors.ContainsKey($Level)) { $colors[$Level] } else { 'White' }
    Write-Host "[$Level] $Message" -ForegroundColor $color
}

function Test-ImageValid {
    param([string]$Path)
    try {
        $img = [System.Drawing.Image]::FromFile($Path)
        $img.Dispose()
        return $true
    } catch {
        return $false
    }
}

function Get-MonitorList {
    $screens = [System.Windows.Forms.Screen]::AllScreens
    $result  = @()

    # Monitor model names, keyed by PnP instance ID (WMI suffixes it with "_0")
    $nameMap = @{}
    try {
        foreach ($wm in (Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -EA Stop | Where-Object Active)) {
            $n = (-join ($wm.UserFriendlyName | Where-Object { $_ } | ForEach-Object { [char]$_ })).Trim()
            if ($n) { $nameMap[$wm.InstanceName -replace '_\d+$', ''] = $n }
        }
    } catch {}

    for ($i = 0; $i -lt $screens.Count; $i++) {
        $s    = $screens[$i]
        $dev  = $s.DeviceName -replace '\\\\.\\',''
        $label= if ($s.Primary) { "$dev (Primary)" } else { "$dev (Monitor $($i+1))" }
        if ($nameMap.Count) {
            foreach ($id in [DisplayDevices]::GetMonitorInstanceIds($s.DeviceName)) {
                if ($nameMap.ContainsKey($id)) { $label += " — $($nameMap[$id])"; break }
            }
        }
        $result += [PSCustomObject]@{ Index=$i; Name=$label; IsPrimary=$s.Primary; Screen=$s }
    }
    return ,$result
}

# Maps a monitor selector to a Screen, or $null if it matches none.
# Accepts: primary | current (monitor under the cursor) | index (0,1,2…) | device name (\\.\DISPLAY1)
function Resolve-TargetScreen {
    param([string]$Monitor)
    $screens = [System.Windows.Forms.Screen]::AllScreens
    switch -Regex ($Monitor) {
        '^primary$' { return [System.Windows.Forms.Screen]::PrimaryScreen }
        '^current$' { return [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position) }
        '^\d+$'     { if ([int]$Monitor -lt $screens.Count) { return $screens[[int]$Monitor] }; return $null }
        default     { return $screens | Where-Object DeviceName -eq $Monitor | Select-Object -First 1 }
    }
}

function Show-ResultDialog {
    param([bool]$Success)
    if ($Success) {
        $text, $title, $icon = "Wallpaper applied successfully!", "Success", 'Information'
    } else {
        $text, $title, $icon = "Failed to apply wallpaper.`nCheck the console for details.", "Error", 'Error'
    }
    [System.Windows.Forms.MessageBox]::Show($text, $title, 'OK', $icon) | Out-Null
}

# ── Background colors ─────────────────────────────────────────────────────────
# Named colors offered by -BgColor and the GUI; any other color is passed as "Custom:#RRGGBB".
$NamedBgColors = [ordered]@{
    'Black'      = [System.Drawing.Color]::FromArgb(  0,   0,   0)
    'White'      = [System.Drawing.Color]::FromArgb(255, 255, 255)
    'Gray'       = [System.Drawing.Color]::FromArgb(128, 128, 128)
    'Dark Gray'  = [System.Drawing.Color]::FromArgb( 64,  64,  64)
    'Navy'       = [System.Drawing.Color]::FromArgb(  0,   0, 128)
    'Dark Green' = [System.Drawing.Color]::FromArgb(  0, 128,   0)
    'Maroon'     = [System.Drawing.Color]::FromArgb(128,   0,   0)
}
$CustomColorChoice = 'Custom…'

# Win32 COLORREF layout: 0x00BBGGRR
function ConvertTo-ColorRef {
    param([System.Drawing.Color]$Color)
    return [uint32](([uint32]$Color.B -shl 16) -bor ([uint32]$Color.G -shl 8) -bor $Color.R)
}

function ConvertFrom-ColorRef {
    param([uint32]$ColorRef)
    return [System.Drawing.Color]::FromArgb($ColorRef -band 0xFF, ($ColorRef -shr 8) -band 0xFF, ($ColorRef -shr 16) -band 0xFF)
}

function ConvertTo-CustomColorValue {
    param([System.Drawing.Color]$Color)
    return 'Custom:#{0:X2}{1:X2}{2:X2}' -f $Color.R, $Color.G, $Color.B
}

# Turns a -BgColor value (named color or "Custom:#RRGGBB") into a COLORREF; unknown values give black.
function Resolve-BgColor {
    param([string]$Value)
    if ($Value -match '^Custom:#([0-9A-Fa-f]{6})$') {
        $rgb = [Convert]::ToInt32($Matches[1], 16)
        return ConvertTo-ColorRef ([System.Drawing.Color]::FromArgb(($rgb -shr 16) -band 0xFF, ($rgb -shr 8) -band 0xFF, $rgb -band 0xFF))
    }
    if ($NamedBgColors.Contains($Value)) { return ConvertTo-ColorRef $NamedBgColors[$Value] }
    return [uint32]0
}

# Current desktop background color via COM; black if COM is unavailable
function Get-DesktopBgColor {
    try {
        return ConvertFrom-ColorRef ([WallpaperCOM]::GetBackgroundColor())
    } catch {
        return [System.Drawing.Color]::Black
    }
}

# ==============================================================================
#  METHOD REGISTRY
#
#  Each method declares its parameters (used to build both the CLI mapping and
#  the GUI options panel) and an Apply block that throws on failure.
#
#  STRICT SEPARATION: each method's Apply block uses ONLY its own static class:
#    COM      → [WallpaperCOM]
#    SPI      → [WallpaperSPI]
#    Registry → [WallpaperRegistry]
#  No method calls helpers belonging to another method.
# ==============================================================================

# IDesktopWallpaper DESKTOP_WALLPAPER_POSITION values
$ComPositions = [ordered]@{ Center = 0; Tile = 1; Stretch = 2; Fit = 3; Fill = 4; Span = 5 }

# Writes the wallpaper path and style to HKCU\Control Panel\Desktop (SPI and Registry methods).
function Set-DesktopWallpaperKey {
    param([string]$Path, [int]$Style, [bool]$Tile)
    $key = 'HKCU:\Control Panel\Desktop'
    Set-ItemProperty $key Wallpaper      $Path -ErrorAction Stop
    Set-ItemProperty $key WallpaperStyle $Style -ErrorAction Stop
    Set-ItemProperty $key TileWallpaper  ([int]$Tile) -ErrorAction Stop
}

$WallpaperMethods = [ordered]@{

    # ── COM (IDesktopWallpaper) ──────────────────────────────────────────────
    COM = @{
        Name        = "COM — IDesktopWallpaper"
        Description = "Uses the Windows Shell COM interface. Per-monitor support, position styles, background color. Most reliable on modern Windows."
        Params      = [ordered]@{
            Monitor = @{
                Label   = "Monitor"
                Type    = "Combo"
                Default = "current"
                Choices = @("current","primary","all")
                CLIName = "Monitor"
                Tooltip = "Target monitor(s) for the wallpaper"
            }
            Position = @{
                Label   = "Position"
                Type    = "Radio"
                Default = "Fill"
                Choices = @($ComPositions.Keys)
                CLIName = "Position"
                Tooltip = "Center: centered · Tile: repeated · Stretch: distorted fill · Fit: letterboxed · Fill: cropped fill · Span: across all monitors"
            }
            BgColor = @{
                Label   = "Background color"
                Type    = "Combo"
                Default = "Black"
                Choices = @($NamedBgColors.Keys) + $CustomColorChoice
                CLIName = "BgColor"
                Tooltip = "Color shown behind the wallpaper when it does not cover the full screen"
            }
        }
        Apply = {
            param([string]$Path, [hashtable]$Params)
            $mon      = $Params.Monitor
            $position = $Params.Position
            $posVal   = if ($ComPositions.Contains($position)) { [uint32]$ComPositions[$position] } else { [uint32]$ComPositions.Fill }
            Write-Log INFO "COM method — monitor:$mon position:$position($posVal) bg:$($Params.BgColor)"

            [WallpaperCOM]::SetBackgroundColor((Resolve-BgColor $Params.BgColor))

            $devPath = $null   # null = every monitor
            if ($mon -ne "all" -and $position -ne "Span") {
                $target = Resolve-TargetScreen $mon
                if (-not $target) {
                    Write-Log WARNING "Monitor '$mon' not found — applying to all"
                } else {
                    $devPath = [WallpaperCOM]::GetMonitorDevPath($target.Bounds.Left, $target.Bounds.Top)
                    if (-not $devPath) {
                        Write-Log WARNING "Could not resolve monitor device path — applying to all"
                    }
                }
            }
            [WallpaperCOM]::SetWallpaper($devPath, $Path, $posVal)
        }
    }

    # ── SPI (SystemParametersInfo) ───────────────────────────────────────────
    SPI = @{
        Name        = "SPI — SystemParametersInfo"
        Description = "Classic Win32 API call. Applies globally (all monitors). Supports tile and fullscreen styles."
        Params      = [ordered]@{
            DisplayMode = @{
                Label   = "Display mode"
                Type    = "Radio"
                Default = "fullscreen"
                Choices = @("fullscreen","tile")
                CLIName = "DisplayMode"
                Tooltip = "fullscreen: centered/stretched · tile: repeated"
            }
            Stretch = @{
                Label   = "Stretch to fill"
                Type    = "Check"
                Default = $true
                CLIName = "Stretch"
                Tooltip = "Stretch image to fill screen (fullscreen mode only)"
                EnabledWhen = @{ DisplayMode = "fullscreen" }
            }
            Spanned = @{
                Label   = "Span across all monitors"
                Type    = "Check"
                Default = $false
                CLIName = "Spanned"
                Tooltip = "Treat all monitors as one wide canvas"
            }
        }
        Apply = {
            param([string]$Path, [hashtable]$Params)
            $mode    = $Params.DisplayMode
            $stretch = [bool]$Params.Stretch
            $spanned = [bool]$Params.Spanned
            Write-Log INFO "SPI method — mode:$mode stretch:$stretch spanned:$spanned"

            # WallpaperStyle: 22 span · 1 tile · 2 stretch · 6 fit
            if     ($spanned)         { Set-DesktopWallpaperKey $Path 22 $false }
            elseif ($mode -eq "tile") { Set-DesktopWallpaperKey $Path 1  $true  }
            elseif ($stretch)         { Set-DesktopWallpaperKey $Path 2  $false }
            else                      { Set-DesktopWallpaperKey $Path 6  $false }

            if (-not [WallpaperSPI]::Refresh($Path)) {
                throw "SystemParametersInfo failed (Win32 error $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))"
            }
        }
    }

    # ── Registry (direct write + SPI refresh) ────────────────────────────────
    Registry = @{
        Name        = "Registry — Direct write"
        Description = "Writes directly to HKCU\Control Panel\Desktop then forces a desktop refresh. May bypass some restrictions."
        Params      = [ordered]@{
            DisplayMode = @{
                Label   = "Display mode"
                Type    = "Radio"
                Default = "fullscreen"
                Choices = @("fullscreen","tile")
                CLIName = "DisplayMode"
                Tooltip = "fullscreen (WallpaperStyle=6) or tile (WallpaperStyle=1)"
            }
        }
        Apply = {
            param([string]$Path, [hashtable]$Params)
            $mode = $Params.DisplayMode
            Write-Log INFO "Registry method — mode:$mode"

            if ($mode -eq "tile") { Set-DesktopWallpaperKey $Path 1 $true }
            else                  { Set-DesktopWallpaperKey $Path 6 $false }

            if (-not [WallpaperRegistry]::Refresh($Path)) {
                Write-Log WARNING "Desktop refresh failed — the wallpaper will appear after the next sign-in"
            }
        }
    }
}

# ==============================================================================
#  APPLY DISPATCHER
# ==============================================================================

# Validates the image, runs the method's Apply block and reports the outcome. Returns $true on success.
function Invoke-SetWallpaper {
    param(
        [string]$Path,
        [string]$MethodKey,
        [hashtable]$Params
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        Write-Log ERROR "Invalid or missing image path: '$Path'"
        return $false
    }
    if (-not (Test-ImageValid $Path)) {
        Write-Log ERROR "File is not a valid image: '$Path'"
        return $false
    }

    $methodDef = $WallpaperMethods[$MethodKey]
    if (-not $methodDef) {
        Write-Log ERROR "Unknown method: '$MethodKey'"
        return $false
    }

    Write-Log INFO "=== Applying wallpaper via $($methodDef.Name) ==="
    try {
        & $methodDef.Apply $Path $Params | Out-Null
        Write-Log SUCCESS "$MethodKey method succeeded"
        return $true
    } catch {
        Write-Log ERROR "$MethodKey method failed: $($_.Exception.Message)"
        return $false
    }
}

# ==============================================================================
#  HELP
# ==============================================================================

if ($Help) {
    Write-Host @"

$AppName

USAGE
  .\wallpaper_setter.ps1 [OPTIONS]
  .\wallpaper_setter.ps1              → opens the GUI

COMMON OPTIONS
  -Path <path>          Image file to set as wallpaper (enables CLI mode)
  -Method <key>         Method: COM (default) | SPI | Registry
  -Help                 Show this help

METHOD-SPECIFIC OPTIONS

  COM   (default, per-monitor)
    -Monitor <value>    primary (default) | all | current | 0 | 1 | 2 …
    -Position <value>   Center | Tile | Stretch | Fit | Fill (default) | Span
    -BgColor <value>    $($NamedBgColors.Keys -join ' | ') | Custom:#RRGGBB   (default: Black)

  SPI   (global, classic Win32)
    -DisplayMode        fullscreen (default) | tile
    -Stretch            Stretch to fill (fullscreen only)
    -Spanned            Span across all monitors

  Registry  (direct HKCU write)
    -DisplayMode        fullscreen (default) | tile

EXAMPLES
  # GUI
  .\wallpaper_setter.ps1

  # COM — set on monitor index 1
  .\wallpaper_setter.ps1 -Path "C:\img.jpg" -Method COM -Monitor 1

  # SPI — tile on all monitors
  .\wallpaper_setter.ps1 -Path "C:\img.jpg" -Method SPI -DisplayMode tile

  # Registry fallback
  .\wallpaper_setter.ps1 -Path "C:\img.jpg" -Method Registry

"@
    exit
}

# ==============================================================================
#  CLI MODE
# ==============================================================================

if (-not [string]::IsNullOrWhiteSpace($Path)) {
    Write-Log INFO "=== $AppName — CLI Mode ==="

    $methodDef = $WallpaperMethods[$Method]
    if (-not $methodDef) {
        Write-Log ERROR "Unknown method '$Method'. Valid: $($WallpaperMethods.Keys -join ', ')"
        exit 1
    }

    # Each method parameter reads the script parameter named by its CLIName
    $cliParams = @{}
    foreach ($pKey in $methodDef.Params.Keys) {
        $pDef = $methodDef.Params[$pKey]
        $val  = Get-Variable -Name $pDef.CLIName -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        if ($val -is [switch]) { $val = $val.IsPresent }
        $cliParams[$pKey] = if ($null -ne $val) { $val } else { $pDef.Default }
    }

    # No dialog in CLI mode: the console log and the exit code report the result
    $ok = Invoke-SetWallpaper -Path $Path -MethodKey $Method -Params $cliParams
    exit ([int](-not $ok))
}

# ==============================================================================
#  GUI MODE
# ==============================================================================

[System.Windows.Forms.Application]::EnableVisualStyles()

$monitors      = Get-MonitorList
$initialMethod = 'COM'

$MethodReferenceText = @"
~~ METHOD REFERENCE ~~



COM :

COM (Component Object Model) is the modern, native Windows Shell interface for managing the desktop wallpaper.
It is the most feature-rich method available: Per-monitor wallpaper support (set a different image on each screen),
All position styles: Center, Tile, Stretch, Fit, Fill, Span, Desktop background color control, and Full Windows 10/11 compatibility.

IMPORTANT: COM is the most commonly blocked method in managed environments. Corporate IT policies, school networks,
and kiosk configurations frequently restrict the Shell COM interface via Group Policy or AppLocker rules. If this method fails, try SPI or Registry instead.



SPI :

SPI is the classic Win32 API call that has existed since Windows 95. It sets the wallpaper globally across all monitors using a single system call:
Simple tile or fullscreen display modes, Optional stretch-to-fill, and Optional span across all monitors (treated as one wide canvas).
Multi-monitor support is limited: SPI cannot address individual screens and always applies the same image to every monitor.
The wallpaper style is written to the registry before the SPI call so that the setting persists after reboot.

SPI is deprecated in the sense that Microsoft no longer extends it, but it remains functional on all current Windows versions.
It is rarely blocked by Group Policy in professional or educational environments, making it your best fallback when COM is unavailable. If COM fails, try this method first.



REGISTRY :

This method bypasses all API layers and writes the wallpaper path and style values directly into the Windows registry key:
HKCU\Control Panel\Desktop. A desktop-refresh system call is then issued to apply the change immediately without requiring a logoff or reboot.

Minimal feature set: fullscreen or tile only. No per-monitor support. No position styles beyond basic fullscreen / tile.

This approach is the most archaic of the three. Use it only as a last resort when both COM and SPI are unavailable.
It is very rarely blocked, and only in hardened environments with advanced registry protection policies (e.g. write restrictions on HKCU enforced via Group Policy or third-party endpoint security software).
"@

# ── Layout ────────────────────────────────────────────────────────────────────
# Fixed-size window: options on the left, 16:9 preview and background color on the right.
$marginX = 14
$marginY = 14
$gap     = 14

$formClientW = 880
$formClientH = 460
$formW = $formClientW + 16  # FixedDialog border ~8px each side
$formH = $formClientH + 39  # title bar ~30px + border ~9px

# Left panel: file row, method group, options group (stretches down to the buttons), buttons
$leftW       = 400
$groupW      = $leftW - $marginX
$fileRowY    = 14
$methodGrpY  = 46
$methodGrpH  = 60
$btnY        = $formClientH - $marginY - 30
$optionsGrpY = $methodGrpY + $methodGrpH + 8
$optionsGrpH = $btnY - $optionsGrpY - 10

# Right panel: preview fills the remaining width at 16:9, color row below it
$previewX      = $marginX + $leftW + $gap
$previewY      = $marginY
$previewW      = $formClientW - $previewX - $marginX
$previewH      = [int]($previewW * 9 / 16)
$previewLabelY = $previewY + $previewH + 4
$colorRowY     = $previewLabelY + 20

# ── Form ──────────────────────────────────────────────────────────────────────
$form = New-Object System.Windows.Forms.Form
$form.Text            = $AppName
$form.Size            = New-Object System.Drawing.Size($formW, $formH)
$form.StartPosition   = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox     = $false

$tooltip = New-Object System.Windows.Forms.ToolTip
$tooltip.AutoPopDelay = 6000
$tooltip.InitialDelay = 400

# ── File picker row ───────────────────────────────────────────────────────────
$fileLabel = New-Object System.Windows.Forms.Label
$fileLabel.Text     = "Image:"
$fileLabel.AutoSize = $true
$fileLabel.Location = New-Object System.Drawing.Point($marginX, ($fileRowY + 4))

$pathBox = New-Object System.Windows.Forms.TextBox
$pathBox.Location = New-Object System.Drawing.Point(60, $fileRowY)
$pathBox.Size     = New-Object System.Drawing.Size(260, 22)
$pathBox.ReadOnly = $true

$browseBtn = New-Object System.Windows.Forms.Button
$browseBtn.Text     = "Browse…"
$browseBtn.Location = New-Object System.Drawing.Point(328, ($fileRowY - 1))
$browseBtn.Size     = New-Object System.Drawing.Size(80, 25)
$tooltip.SetToolTip($browseBtn, "Select an image file (jpg, png, bmp, gif, tiff)")

# ── Method selector (radio buttons) ───────────────────────────────────────────
$methodGroup = New-Object System.Windows.Forms.GroupBox
$methodGroup.Text     = "Method"
$methodGroup.Location = New-Object System.Drawing.Point($marginX, $methodGrpY)
$methodGroup.Size     = New-Object System.Drawing.Size($groupW, $methodGrpH)

$methodRadios = [ordered]@{}
$mx = 10
foreach ($mKey in $WallpaperMethods.Keys) {
    $rb = New-Object System.Windows.Forms.RadioButton
    $rb.Text     = $mKey
    $rb.Tag      = $mKey
    $rb.AutoSize = $true
    $rb.Location = New-Object System.Drawing.Point($mx, 24)
    $rb.Checked  = ($mKey -eq $initialMethod)
    $tooltip.SetToolTip($rb, $WallpaperMethods[$mKey].Description)
    $methodGroup.Controls.Add($rb)
    $methodRadios[$mKey] = $rb
    $mx += 130
}

# ── Params panel (dynamic, per method) ────────────────────────────────────────
$paramsGroup = New-Object System.Windows.Forms.GroupBox
$paramsGroup.Text     = "Options"
$paramsGroup.Location = New-Object System.Drawing.Point($marginX, $optionsGrpY)
$paramsGroup.Size     = New-Object System.Drawing.Size($groupW, $optionsGrpH)

$paramsScroll = New-Object System.Windows.Forms.Panel
$paramsScroll.Location   = New-Object System.Drawing.Point(4, 18)
$paramsScroll.Size       = New-Object System.Drawing.Size(($groupW - 8), ($optionsGrpH - 22))
$paramsScroll.AutoScroll = $true
$paramsGroup.Controls.Add($paramsScroll)

$paramsInner = New-Object System.Windows.Forms.Panel
$paramsInner.Location = New-Object System.Drawing.Point(0, 0)
$paramsInner.Width    = $paramsScroll.Width - 20
$paramsInner.Height   = 10
$paramsScroll.Controls.Add($paramsInner)

# ── Preview box (16:9) ────────────────────────────────────────────────────────
$previewBox = New-Object System.Windows.Forms.PictureBox
$previewBox.Location    = New-Object System.Drawing.Point($previewX, $previewY)
$previewBox.Size        = New-Object System.Drawing.Size($previewW, $previewH)
$previewBox.BorderStyle = 'FixedSingle'
$previewBox.SizeMode    = 'Zoom'
$previewBox.BackColor   = [System.Drawing.Color]::FromArgb(220,220,220)
$tooltip.SetToolTip($previewBox, "Preview of selected image")

$previewLabel = New-Object System.Windows.Forms.Label
$previewLabel.Text      = "Preview (16:9)"
$previewLabel.AutoSize  = $true
$previewLabel.ForeColor = [System.Drawing.Color]::Gray
$previewLabel.Location  = New-Object System.Drawing.Point($previewX, $previewLabelY)

# ── Background color row (right side) ─────────────────────────────────────────
# The swatch only displays the color; the "Change…" button opens the picker.
$bgColorLabel = New-Object System.Windows.Forms.Label
$bgColorLabel.Text     = "Background color:"
$bgColorLabel.AutoSize = $true
$bgColorLabel.Location = New-Object System.Drawing.Point($previewX, ($colorRowY + 7))

$bgColorSwatch = New-Object System.Windows.Forms.Panel
$bgColorSwatch.Location    = New-Object System.Drawing.Point(($previewX + 120), $colorRowY)
$bgColorSwatch.Size        = New-Object System.Drawing.Size(28, 28)
$bgColorSwatch.BorderStyle = 'FixedSingle'
$bgColorSwatch.BackColor   = Get-DesktopBgColor

$bgColorBtn = New-Object System.Windows.Forms.Button
$bgColorBtn.Text     = "Change…"
$bgColorBtn.Location = New-Object System.Drawing.Point(($previewX + 156), $colorRowY)
$bgColorBtn.Size     = New-Object System.Drawing.Size(80, 28)
$tooltip.SetToolTip($bgColorBtn, "Set the desktop background color (visible when wallpaper doesn't fill the screen)")

# ── Action buttons ────────────────────────────────────────────────────────────
$applyBtn = New-Object System.Windows.Forms.Button
$applyBtn.Text     = "Apply"
$applyBtn.Location = New-Object System.Drawing.Point($marginX, $btnY)
$applyBtn.Size     = New-Object System.Drawing.Size(100, 30)
$tooltip.SetToolTip($applyBtn, "Apply the wallpaper with the chosen settings")

$exitBtn = New-Object System.Windows.Forms.Button
$exitBtn.Text     = "Exit"
$exitBtn.Location = New-Object System.Drawing.Point(($marginX + 110), $btnY)
$exitBtn.Size     = New-Object System.Drawing.Size(100, 30)
$tooltip.SetToolTip($exitBtn, "Close without applying")

$infoBtn = New-Object System.Windows.Forms.Button
$infoBtn.Text     = "i"
$infoBtn.Font     = New-Object System.Drawing.Font("Georgia", 11, [System.Drawing.FontStyle]::Italic)
$infoBtn.Location = New-Object System.Drawing.Point(($marginX + 220), $btnY)
$infoBtn.Size     = New-Object System.Drawing.Size(30, 30)
$tooltip.SetToolTip($infoBtn, "About the available methods")

# ── Options panel state ───────────────────────────────────────────────────────
# Controls of the current options panel, keyed by parameter name (rebuilt on method change).
# Radio parameters store a hashtable choice → RadioButton.
$controlStore = @{}

$script:CustomColor     = [System.Drawing.Color]::Black   # color behind the "Custom…" choice
$script:ColorSwatchCtl  = $null                           # swatch next to the BgColor combo
$script:BgColorChanging = $false                          # re-entrancy guard for the BgColor combo

function Get-ActiveMethodKey {
    return ($methodRadios.GetEnumerator() | Where-Object { $_.Value.Checked } | Select-Object -First 1).Key
}

# Shows a color on the main swatch and on the Options panel swatch
function Sync-BgColorDisplay {
    param([System.Drawing.Color]$Color)
    $bgColorSwatch.BackColor = $Color
    if ($script:ColorSwatchCtl -and -not $script:ColorSwatchCtl.IsDisposed) {
        $script:ColorSwatchCtl.BackColor = $Color
    }
}

# Handler of the BgColor combo: "Custom…" opens the color picker, named colors update the swatches
$onBgColorSelected = {
    if ($script:BgColorChanging) { return }
    $combo = $args[0]
    if ($null -eq $combo.SelectedItem) { return }
    $sel = $combo.SelectedItem.ToString()

    if ($sel -eq $CustomColorChoice) {
        # Guard: reverting SelectedIndex below must not reopen the dialog
        $script:BgColorChanging = $true
        $cd = New-Object System.Windows.Forms.ColorDialog
        $cd.Color    = $script:CustomColor
        $cd.FullOpen = $true
        if ($cd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $script:CustomColor = $cd.Color
            Sync-BgColorDisplay $cd.Color
        } else {
            $combo.SelectedIndex = 0
        }
        $cd.Dispose()
        $script:BgColorChanging = $false
    } elseif ($NamedBgColors.Contains($sel)) {
        Sync-BgColorDisplay $NamedBgColors[$sel]
    }
}

# Adds a parameter caption to the options panel at $Y; returns the Y of the next row
function Add-ParamLabel {
    param([string]$Text, [int]$Y)
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text     = "${Text}:"
    $lbl.AutoSize = $true
    $lbl.Location = New-Object System.Drawing.Point(10, $Y)
    $paramsInner.Controls.Add($lbl)
    return $Y + 22
}

# ── Build params panel for a given method ─────────────────────────────────────
function Update-ParamsPanel {
    param([string]$MethodKey)

    $paramsInner.Controls.Clear()
    $controlStore.Clear()
    $script:CustomColor     = [System.Drawing.Color]::Black
    $script:ColorSwatchCtl  = $null
    $script:BgColorChanging = $false

    $methodDef = $WallpaperMethods[$MethodKey]
    if (-not $methodDef) { return }

    $enabledWhen = @()   # checkboxes whose Enabled state follows a radio choice
    $y = 6

    foreach ($pKey in $methodDef.Params.Keys) {
        $pDef = $methodDef.Params[$pKey]

        switch ($pDef.Type) {

            "Radio" {
                $y = Add-ParamLabel $pDef.Label $y
                $radioGroup = @{}
                foreach ($choice in $pDef.Choices) {
                    $rb = New-Object System.Windows.Forms.RadioButton
                    $rb.Text     = $choice
                    $rb.Tag      = $choice
                    $rb.AutoSize = $true
                    $rb.Location = New-Object System.Drawing.Point(20, $y)
                    $rb.Checked  = ($choice -eq $pDef.Default)
                    $tooltip.SetToolTip($rb, $pDef.Tooltip)
                    $paramsInner.Controls.Add($rb)
                    $radioGroup[$choice] = $rb
                    $y += 22
                }
                $controlStore[$pKey] = $radioGroup
            }

            "Check" {
                $cb = New-Object System.Windows.Forms.CheckBox
                $cb.Text     = $pDef.Label
                $cb.Checked  = [bool]$pDef.Default
                $cb.AutoSize = $true
                $cb.Location = New-Object System.Drawing.Point(10, $y)
                $tooltip.SetToolTip($cb, $pDef.Tooltip)
                $paramsInner.Controls.Add($cb)
                $controlStore[$pKey] = $cb

                if ($pDef.EnabledWhen) {
                    $dep = $pDef.EnabledWhen.GetEnumerator() | Select-Object -First 1
                    $enabledWhen += @{ Target = $cb; DepKey = $dep.Key; DepVal = $dep.Value }
                }
                $y += 26
            }

            "Combo" {
                $y = Add-ParamLabel $pDef.Label $y

                $cb = New-Object System.Windows.Forms.ComboBox
                $cb.Location      = New-Object System.Drawing.Point(20, $y)
                $cb.Size          = New-Object System.Drawing.Size(200, 22)
                $cb.DropDownStyle = 'DropDownList'
                $tooltip.SetToolTip($cb, $pDef.Tooltip)

                foreach ($c in $pDef.Choices) { [void]$cb.Items.Add($c) }
                if ($pKey -eq "Monitor") {
                    foreach ($m in $monitors) { [void]$cb.Items.Add($m.Name) }
                }
                $cb.SelectedIndex = [Math]::Max(0, $cb.Items.IndexOf($pDef.Default))

                if ($pKey -eq "BgColor") {
                    $desktopColor = Get-DesktopBgColor
                    $colorSwatch = New-Object System.Windows.Forms.Panel
                    $colorSwatch.Location    = New-Object System.Drawing.Point(228, ($y + 2))
                    $colorSwatch.Size        = New-Object System.Drawing.Size(18, 18)
                    $colorSwatch.BorderStyle = 'FixedSingle'
                    $colorSwatch.BackColor   = $desktopColor
                    $paramsInner.Controls.Add($colorSwatch)

                    $script:CustomColor    = $desktopColor
                    $script:ColorSwatchCtl = $colorSwatch
                    $cb.Add_SelectedIndexChanged($onBgColorSelected)
                }

                $paramsInner.Controls.Add($cb)
                $controlStore[$pKey] = $cb
                $y += 28
            }

            "Text" {
                $y = Add-ParamLabel $pDef.Label $y

                $tb = New-Object System.Windows.Forms.TextBox
                $tb.Text     = $pDef.Default
                $tb.Location = New-Object System.Drawing.Point(20, $y)
                $tb.Size     = New-Object System.Drawing.Size(200, 22)
                $tooltip.SetToolTip($tb, $pDef.Tooltip)
                $paramsInner.Controls.Add($tb)
                $controlStore[$pKey] = $tb
                $y += 28
            }
        }
    }

    # EnabledWhen wiring, once every radio group exists. GetNewClosure keeps $source and
    # $target bound after this function returns, when the handler actually runs.
    foreach ($job in $enabledWhen) {
        $radios = $controlStore[$job.DepKey]
        if (-not $radios -or -not $radios[$job.DepVal]) { continue }
        $source = $radios[$job.DepVal]
        $target = $job.Target
        $sync   = { $target.Enabled = $source.Checked }.GetNewClosure()
        foreach ($rb in $radios.Values) { $rb.Add_CheckedChanged($sync) }
        & $sync
    }

    $paramsInner.Height = [Math]::Max($y + 10, $paramsScroll.Height)
    $paramsScroll.AutoScrollPosition = New-Object System.Drawing.Point(0, 0)
}

# ── Read current GUI param values ─────────────────────────────────────────────
function Get-GUIParams {
    param([string]$MethodKey)

    $result = @{}
    $params = $WallpaperMethods[$MethodKey].Params
    foreach ($pKey in $params.Keys) {
        $pDef = $params[$pKey]
        $ctl  = $controlStore[$pKey]
        $val  = $pDef.Default

        if ($ctl) {
            switch ($pDef.Type) {
                "Radio" {
                    $checked = $ctl.GetEnumerator() | Where-Object { $_.Value.Checked } | Select-Object -First 1
                    if ($checked) { $val = $checked.Key }
                }
                "Check" { $val = $ctl.Checked }
                "Combo" {
                    if ($ctl.SelectedItem) {
                        $val = $ctl.SelectedItem.ToString()
                        if ($pKey -eq "Monitor") {
                            # Monitor entries from the list → device name (\\.\DISPLAYn)
                            $m = $monitors | Where-Object Name -eq $val | Select-Object -First 1
                            if ($m) { $val = $m.Screen.DeviceName }
                        } elseif ($pKey -eq "BgColor" -and $val -eq $CustomColorChoice) {
                            $val = ConvertTo-CustomColorValue $script:CustomColor
                        }
                    }
                }
                "Text" { $val = $ctl.Text }
            }
        }
        $result[$pKey] = $val
    }
    return $result
}

# ── Method radio buttons ──────────────────────────────────────────────────────
foreach ($rb in $methodRadios.Values) {
    $rb.Add_CheckedChanged({
        if ($args[0].Checked) { Update-ParamsPanel -MethodKey $args[0].Tag }
    })
}

# ── Browse button ─────────────────────────────────────────────────────────────
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Filter = 'Images|*.jpg;*.jpeg;*.png;*.bmp;*.gif;*.tif;*.tiff'

$browseBtn.Add_Click({
    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $pathBox.Text = $dialog.FileName
        try {
            if ($previewBox.Image) { $previewBox.Image.Dispose(); $previewBox.Image = $null }
            # Load from memory so the file is not locked while it is previewed
            $bytes = [System.IO.File]::ReadAllBytes($dialog.FileName)
            $previewBox.Image = [System.Drawing.Image]::FromStream((New-Object System.IO.MemoryStream (,$bytes)))
        } catch {
            [System.Windows.Forms.MessageBox]::Show("Could not load image preview.", "Warning", 'OK', 'Warning') | Out-Null
        }
    }
})

# ── Background color "Change…" button ────────────────────────────────────────
# Picks a color, shows it on both swatches, selects "Custom…" and applies it right away via COM.
$bgColorBtn.Add_Click({
    $cd = New-Object System.Windows.Forms.ColorDialog
    $cd.Color    = $bgColorSwatch.BackColor
    $cd.FullOpen = $true
    if ($cd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $pickedColor = $cd.Color
        $script:CustomColor = $pickedColor
        Sync-BgColorDisplay $pickedColor

        # Select "Custom…" in the Options panel without reopening the color dialog
        $comboCtl = $controlStore["BgColor"]
        if ($comboCtl) {
            $customIdx = $comboCtl.Items.IndexOf($CustomColorChoice)
            if ($customIdx -ge 0) {
                $script:BgColorChanging = $true
                $comboCtl.SelectedIndex = $customIdx
                $script:BgColorChanging = $false
            }
        }

        try {
            [WallpaperCOM]::SetBackgroundColor((ConvertTo-ColorRef $pickedColor))
            Write-Log SUCCESS "Background color applied: R=$($pickedColor.R) G=$($pickedColor.G) B=$($pickedColor.B)"
        } catch {
            Write-Log WARNING "Could not apply background color immediately (COM unavailable): $($_.Exception.Message)"
        }
    }
    $cd.Dispose()
})

# ── Apply / Exit / Info buttons ───────────────────────────────────────────────
$applyBtn.Add_Click({
    $activeMethod = Get-ActiveMethodKey
    if (-not $activeMethod) { return }

    $ok = Invoke-SetWallpaper -Path $pathBox.Text -MethodKey $activeMethod -Params (Get-GUIParams -MethodKey $activeMethod)

    # Refresh swatch to reflect the actual applied BG color
    if ($ok) { $bgColorSwatch.BackColor = Get-DesktopBgColor }
    Show-ResultDialog $ok
})

$exitBtn.Add_Click({ $form.Close() })

$infoBtn.Add_Click({
    $infoForm = New-Object System.Windows.Forms.Form
    $infoForm.Text            = "$AppName — Method Reference"
    $infoForm.Size            = New-Object System.Drawing.Size(560, 520)
    $infoForm.MinimumSize     = New-Object System.Drawing.Size(400, 300)
    $infoForm.StartPosition   = "CenterParent"
    $infoForm.FormBorderStyle = "Sizable"
    $infoForm.MaximizeBox     = $true
    $infoForm.MinimizeBox     = $false
    $infoForm.Padding         = New-Object System.Windows.Forms.Padding(10)

    $tb = New-Object System.Windows.Forms.RichTextBox
    $tb.Text        = $MethodReferenceText
    $tb.ReadOnly    = $true
    $tb.BorderStyle = "None"
    $tb.ScrollBars  = "Vertical"
    $tb.WordWrap    = $true
    $tb.BackColor   = $infoForm.BackColor
    $tb.Font        = New-Object System.Drawing.Font("Consolas", 9)
    $tb.Dock        = "Fill"

    $infoForm.Controls.Add($tb)
    $infoForm.ShowDialog($form) | Out-Null
    $infoForm.Dispose()
})

# Release the dialog and the preview image on close
$form.Add_FormClosed({
    $dialog.Dispose()
    if ($previewBox.Image) { $previewBox.Image.Dispose(); $previewBox.Image = $null }
})

# ── Assemble form ─────────────────────────────────────────────────────────────
$form.Controls.AddRange(@(
    $fileLabel, $pathBox, $browseBtn,
    $methodGroup, $paramsGroup,
    $previewBox, $previewLabel,
    $bgColorLabel, $bgColorSwatch, $bgColorBtn,
    $applyBtn, $exitBtn, $infoBtn
))

Update-ParamsPanel -MethodKey $initialMethod

$form.ShowDialog() | Out-Null