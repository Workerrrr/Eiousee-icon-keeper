# =============================================================
#  IconKeeper.ps1  -  save / restore desktop icon positions
#
#  Usage:
#    powershell -NoProfile -ExecutionPolicy Bypass -File IconKeeper.ps1 -Action Save
#    powershell -NoProfile -ExecutionPolicy Bypass -File IconKeeper.ps1 -Action Restore
#    powershell -NoProfile -ExecutionPolicy Bypass -File IconKeeper.ps1 -Action Restore -File <json>
#    powershell -NoProfile -ExecutionPolicy Bypass -File IconKeeper.ps1 -List
#
#  Or double-click the .bat wrappers:
#    save-icons.bat     - save the current layout
#    restore-icons.bat  - restore the newest saved layout
#
#  How it works:
#    Reads/writes icon positions directly on the desktop listview
#    (SysListView32) through the standard LVM_GETITEMPOSITION /
#    LVM_SETITEMPOSITION messages. No registry edits, no explorer
#    restart, no black screen. Same technique as DesktopOK/ReIcon.
#
#  Notes:
#    - Invisible for ~150 icons: sub-second.
#    - Icons added since the save keep their place; removed icons are skipped.
#    - Requires "auto arrange" (自动排列图标) to be OFF.
# =============================================================
param(
    [ValidateSet('Save','Restore')][string]$Action = 'Save',
    [string]$File = '',
    [switch]$List
)
$ErrorActionPreference = 'Stop'

$toolDir = $PSScriptRoot
if (-not $toolDir) { $toolDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$saveDir = Join-Path $toolDir 'saved-layouts'
if (-not (Test-Path $saveDir)) { New-Item -ItemType Directory -Path $saveDir -Force | Out-Null }
$logPath = Join-Path $toolDir 'icon-keeper.log'
try { Start-Transcript -Path $logPath -Append -ErrorAction SilentlyContinue } catch { }

# =============================================================
#  C# core - talks to the desktop listview in explorer.exe
# =============================================================
$csharp = @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class DesktopIcons
{
    const uint LVM_GETITEMCOUNT    = 0x1004;
    const uint LVM_GETITEMW        = 0x104B;
    const uint LVM_GETITEMPOSITION = 0x1010;
    const uint LVM_SETITEMPOSITION = 0x100F;
    const int  LVIF_TEXT           = 1;

    const int PROCESS_VM_OPERATION = 0x0008;
    const int PROCESS_VM_READ      = 0x0010;
    const int PROCESS_VM_WRITE     = 0x0020;

    const int  MEM_COMMIT   = 0x1000;
    const uint PAGE_READWRITE = 0x04;
    const uint MEM_RELEASE  = 0x8000;

    const int REMOTE_SIZE = 4096;
    const int TEXT_OFFSET = 512;
    const int TEXT_SIZE   = 520;

    [StructLayout(LayoutKind.Sequential)]
    public struct POINT { public int X; public int Y; }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct LVITEMW
    {
        public int mask;
        public int iItem;
        public int iSubItem;
        public int state;
        public int stateMask;
        public IntPtr pszText;
        public int cchTextMax;
        public int iImage;
        public IntPtr lParam;
        public int iIndent;
        public int iGroupId;
        public int cColumns;
        public IntPtr puColumns;
        public IntPtr piColFmt;
        public int iGroup;
    }

    delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern IntPtr FindWindow(string lpClassName, string lpWindowName);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern IntPtr FindWindowEx(IntPtr hWndParent, IntPtr hWndChildAfter, string lpszClass, string lpszWindow);

    [DllImport("user32.dll")]
    static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll")]
    static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll")]
    static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("kernel32.dll")]
    static extern IntPtr OpenProcess(int dwDesiredAccess, bool bInheritHandle, uint dwProcessId);

    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr hObject);

    [DllImport("kernel32.dll")]
    static extern IntPtr VirtualAllocEx(IntPtr hProcess, IntPtr lpAddress, IntPtr dwSize, uint flAllocationType, uint flProtect);

    [DllImport("kernel32.dll")]
    static extern bool VirtualFreeEx(IntPtr hProcess, IntPtr lpAddress, IntPtr dwSize, uint dwFreeType);

    [DllImport("kernel32.dll")]
    static extern bool WriteProcessMemory(IntPtr hProcess, IntPtr lpBaseAddress, byte[] lpBuffer, IntPtr nSize, out IntPtr lpNumberOfBytesWritten);

    [DllImport("kernel32.dll")]
    static extern bool ReadProcessMemory(IntPtr hProcess, IntPtr lpBaseAddress, byte[] lpBuffer, IntPtr nSize, out IntPtr lpNumberOfBytesRead);

    static IntPtr lv = IntPtr.Zero;
    static IntPtr proc = IntPtr.Zero;
    static IntPtr remote = IntPtr.Zero;

    static IntPtr FindShellDefView()
    {
        IntPtr progman = FindWindow("Progman", null);
        IntPtr dv = FindWindowEx(progman, IntPtr.Zero, "SHELLDLL_DefView", null);
        if (dv != IntPtr.Zero) return dv;
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr h, IntPtr l)
        {
            IntPtr d = FindWindowEx(h, IntPtr.Zero, "SHELLDLL_DefView", null);
            if (d != IntPtr.Zero) { found = d; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    public static IntPtr FindDesktopListView()
    {
        IntPtr dv = FindShellDefView();
        if (dv == IntPtr.Zero) return IntPtr.Zero;
        return FindWindowEx(dv, IntPtr.Zero, "SysListView32", null);
    }

    static bool Init()
    {
        if (lv == IntPtr.Zero) lv = FindDesktopListView();
        if (lv == IntPtr.Zero) return false;
        if (proc != IntPtr.Zero) return true;
        uint pid;
        GetWindowThreadProcessId(lv, out pid);
        if (pid == 0) return false;
        proc = OpenProcess(PROCESS_VM_OPERATION | PROCESS_VM_READ | PROCESS_VM_WRITE, false, pid);
        if (proc == IntPtr.Zero) return false;
        remote = VirtualAllocEx(proc, IntPtr.Zero, (IntPtr)REMOTE_SIZE, MEM_COMMIT, PAGE_READWRITE);
        return remote != IntPtr.Zero;
    }

    public static void DisposeRemote()
    {
        if (remote != IntPtr.Zero) VirtualFreeEx(proc, remote, IntPtr.Zero, MEM_RELEASE);
        if (proc != IntPtr.Zero) CloseHandle(proc);
        remote = IntPtr.Zero;
        proc = IntPtr.Zero;
        lv = IntPtr.Zero;
    }

    public static int GetItemCount()
    {
        if (!Init()) throw new System.Exception("desktop listview not found or not accessible");
        return (int)(long)SendMessage(lv, LVM_GETITEMCOUNT, IntPtr.Zero, IntPtr.Zero);
    }

    public static string GetItemName(int index)
    {
        if (!Init()) throw new System.Exception("desktop listview not found or not accessible");
        LVITEMW item = new LVITEMW();
        item.mask = LVIF_TEXT;
        item.iItem = index;
        item.iSubItem = 0;
        item.pszText = (IntPtr)(remote.ToInt64() + TEXT_OFFSET);
        item.cchTextMax = 260;
        int size = Marshal.SizeOf(typeof(LVITEMW));
        IntPtr local = Marshal.AllocHGlobal(size);
        try
        {
            Marshal.StructureToPtr(item, local, false);
            byte[] buf = new byte[size];
            Marshal.Copy(local, buf, 0, size);
            IntPtr written;
            WriteProcessMemory(proc, remote, buf, (IntPtr)size, out written);
        }
        finally { Marshal.FreeHGlobal(local); }

        SendMessage(lv, LVM_GETITEMW, (IntPtr)index, remote);

        byte[] text = new byte[TEXT_SIZE];
        IntPtr read;
        ReadProcessMemory(proc, (IntPtr)(remote.ToInt64() + TEXT_OFFSET), text, (IntPtr)TEXT_SIZE, out read);
        string s = Encoding.Unicode.GetString(text);
        int nul = s.IndexOf('\0');
        if (nul >= 0) s = s.Substring(0, nul);
        return s;
    }

    public static POINT GetItemPosition(int index)
    {
        if (!Init()) throw new System.Exception("desktop listview not found or not accessible");
        SendMessage(lv, LVM_GETITEMPOSITION, (IntPtr)index, remote);
        byte[] pt = new byte[8];
        IntPtr read;
        ReadProcessMemory(proc, remote, pt, (IntPtr)pt.Length, out read);
        POINT p = new POINT();
        p.X = BitConverter.ToInt32(pt, 0);
        p.Y = BitConverter.ToInt32(pt, 4);
        return p;
    }

    public static void SetItemPosition(int index, int x, int y)
    {
        if (!Init()) throw new System.Exception("desktop listview not found or not accessible");
        uint lo = (uint)(x & 0xFFFF);
        uint hi = (uint)(y & 0xFFFF);
        long lp = ((long)hi << 16) | (long)lo;
        SendMessage(lv, LVM_SETITEMPOSITION, (IntPtr)index, (IntPtr)lp);
    }
}
'@
$compileWarning = $null
try {
    Add-Type -TypeDefinition $csharp -Language CSharp -ErrorAction Stop
} catch {
    # PS 5.1 escalates compiler WARNINGS to errors when ErrorActionPreference is Stop;
    # accept the build as long as the type actually got registered below.
    $compileWarning = $_.Exception.Message
}
if ($null -eq ('DesktopIcons' -as [type])) {
    Write-Output ('ERROR: C# compile failed: ' + $compileWarning)
    try { Stop-Transcript | Out-Null } catch { }
    exit 1
}

function Get-SavedLayoutFile {
    param([string]$p)
    if ($p) { return $p }
    $latest = Get-ChildItem $saveDir -Filter 'desktop-icons_*.json' | Sort-Object Name -Descending | Select-Object -First 1
    if ($null -eq $latest) { return $null }
    return $latest.FullName
}

Write-Output ('IconKeeper ' + $Action + '   ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))

if ($List) {
    $files = @(Get-ChildItem $saveDir -Filter 'desktop-icons_*.json' | Sort-Object Name -Descending)
    if ($files.Count -eq 0) { Write-Output 'no saved layouts yet' }
    else { $files | ForEach-Object { Write-Output ('  ' + $_.Name) } }
    try { Stop-Transcript | Out-Null } catch { }
    exit 0
}

$lv = [DesktopIcons]::FindDesktopListView()
if ($lv -eq [IntPtr]::Zero) {
    Write-Output 'ERROR: desktop listview (SysListView32) not found - is Explorer running?'
    try { Stop-Transcript | Out-Null } catch { }
    exit 1
}

if ($Action -eq 'Save') {
    $count = [DesktopIcons]::GetItemCount()
    Write-Output ('desktop items: ' + $count)
    $items = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $count; $i++) {
        $name = [DesktopIcons]::GetItemName($i)
        $pos  = [DesktopIcons]::GetItemPosition($i)
        $items.Add([pscustomobject]@{ name = $name; x = $pos.X; y = $pos.Y })
    }
    [DesktopIcons]::DisposeRemote()
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $outFile = Join-Path $saveDir ('desktop-icons_' + $stamp + '.json')
    $payload = [pscustomobject]@{
        version = 1
        savedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        icons   = $items.ToArray()
    }
    $payload | ConvertTo-Json -Depth 5 | Set-Content -Path $outFile -Encoding UTF8
    # retention: keep the newest 40 saved layouts
    $all = @(Get-ChildItem $saveDir -Filter 'desktop-icons_*.json' | Sort-Object Name -Descending)
    if ($all.Count -gt 40) {
        $all | Select-Object -Skip 40 | ForEach-Object { Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue }
    }
    Write-Output ('saved: ' + $outFile + '  (' + $items.Count + ' icons)')
    Write-Output 'done.'
}
else {
    $src = Get-SavedLayoutFile $File
    if ($null -eq $src) {
        Write-Output 'ERROR: no saved layout found - run Save first.'
        try { Stop-Transcript | Out-Null } catch { }
        exit 1
    }
    Write-Output ('restoring from: ' + $src)
    $payload = Get-Content -Path $src -Raw -Encoding UTF8 | ConvertFrom-Json
    $saved = @($payload.icons)
    $count = [DesktopIcons]::GetItemCount()

    # map current items: display name -> queue of indices (handles duplicate names)
    $current = @{}
    for ($i = 0; $i -lt $count; $i++) {
        $n = [DesktopIcons]::GetItemName($i)
        if (-not $current.ContainsKey($n)) { $current[$n] = New-Object 'System.Collections.Generic.Queue[int]' }
        $current[$n].Enqueue($i)
    }

    $moved = 0
    $missing = New-Object System.Collections.Generic.List[string]
    $expected = @{}
    foreach ($s in $saved) {
        $q = $current[$s.name]
        if ($null -ne $q -and $q.Count -gt 0) {
            $idx = $q.Dequeue()
            [DesktopIcons]::SetItemPosition($idx, [int]$s.x, [int]$s.y)
            $expected[$idx] = @([int]$s.x, [int]$s.y)
            $moved++
        } else {
            $missing.Add([string]$s.name)
        }
    }

    # verification: read every touched position back
    $bad = 0
    foreach ($idx in $expected.Keys) {
        $pos = [DesktopIcons]::GetItemPosition($idx)
        $ex = $expected[$idx]
        if ($pos.X -ne $ex[0] -or $pos.Y -ne $ex[1]) { $bad++ }
    }
    $extra = 0
    foreach ($k in $current.Keys) { $extra += $current[$k].Count }
    [DesktopIcons]::DisposeRemote()

    Write-Output ('moved  : ' + $moved)
    Write-Output ('verify : ' + ($moved - $bad) + ' ok, ' + $bad + ' mismatch')
    if ($missing.Count -gt 0) { Write-Output ('missing (in save, not on desktop now): ' + ($missing -join ', ')) }
    if ($extra -gt 0) { Write-Output ('new icons left in place: ' + $extra) }
    if ($bad -gt 0) {
        Write-Output 'WARNING: some positions did not stick - check that "auto arrange" (自动排列图标) is OFF.'
    } else {
        Write-Output 'done - desktop icons should be back in place.'
    }
}
try { Stop-Transcript | Out-Null } catch { }
