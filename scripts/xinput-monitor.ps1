<#
.SYNOPSIS
  Muestra en vivo el estado de los mandos XInput (slots 0 a 3) del PC (PLAN.md, sección 8).

.DESCRIPTION
  Usa XInputGetStateEx (ordinal 100 de xinput1_4.dll), que a diferencia de XInputGetState
  también informa el botón Guide/HOME. Imprime una línea cada vez que cambia el estado de un mando,
  y avisa cuando un slot se conecta o desconecta. Ctrl+C para salir.
#>
[CmdletBinding()]
param(
    [int]$Seconds   = 0,     # 0 = sin límite
    [int]$IntervalMs = 15,
    [int]$Deadzone  = 4000   # cambios de stick menores que esto no se imprimen solos
)

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class XInputMon {
    [StructLayout(LayoutKind.Sequential)]
    public struct GAMEPAD { public ushort Buttons; public byte LT; public byte RT; public short LX; public short LY; public short RX; public short RY; }
    [StructLayout(LayoutKind.Sequential)]
    public struct STATE { public uint Packet; public GAMEPAD Pad; }
    [DllImport("xinput1_4.dll", EntryPoint = "#100")]
    public static extern uint GetStateEx(uint index, out STATE state);
}
'@

# Array de pares (máscara, nombre): un hashtable con claves enteras se indexaría por posición.
$buttonNames = @(
    @(0x0001, 'Arriba'), @(0x0002, 'Abajo'), @(0x0004, 'Izq'), @(0x0008, 'Der'),
    @(0x0010, 'Start'),  @(0x0020, 'Back'),  @(0x0040, 'L3'),  @(0x0080, 'R3'),
    @(0x0100, 'LB'),     @(0x0200, 'RB'),    @(0x0400, 'Guide'),
    @(0x1000, 'A'),      @(0x2000, 'B'),     @(0x4000, 'X'),   @(0x8000, 'Y')
)

function Format-Pad($p) {
    $b = ($buttonNames | Where-Object { $p.Buttons -band $_[0] } | ForEach-Object { $_[1] }) -join ' '
    'LS({0,6},{1,6}) RS({2,6},{3,6}) LT {4,3} RT {5,3}  [{6}]' -f $p.LX, $p.LY, $p.RX, $p.RY, $p.LT, $p.RT, $b
}

$last = @{}
$sw = [Diagnostics.Stopwatch]::StartNew()
Write-Host 'Leyendo XInput (Ctrl+C para salir)...' -ForegroundColor Cyan
while ($Seconds -le 0 -or $sw.Elapsed.TotalSeconds -lt $Seconds) {
    foreach ($i in 0..3) {
        $s = New-Object XInputMon+STATE
        $ok = [XInputMon]::GetStateEx($i, [ref]$s) -eq 0
        $prev = $last[$i]
        if (-not $ok) {
            if ($prev) { Write-Host ("{0:HH:mm:ss.fff} slot {1}: desconectado" -f (Get-Date), $i) -ForegroundColor Yellow; $last.Remove($i) }
            continue
        }
        if (-not $prev) {
            Write-Host ("{0:HH:mm:ss.fff} slot {1}: conectado" -f (Get-Date), $i) -ForegroundColor Green
        } elseif ($prev.Packet -eq $s.Packet) {
            continue
        } else {
            $a = $prev.Pad; $p = $s.Pad
            $moved = [math]::Abs($a.LX - $p.LX) -ge $Deadzone -or [math]::Abs($a.LY - $p.LY) -ge $Deadzone -or
                     [math]::Abs($a.RX - $p.RX) -ge $Deadzone -or [math]::Abs($a.RY - $p.RY) -ge $Deadzone
            if ($a.Buttons -eq $p.Buttons -and $a.LT -eq $p.LT -and $a.RT -eq $p.RT -and -not $moved) { continue }
        }
        Write-Host ("{0:HH:mm:ss.fff} slot {1}: {2}" -f (Get-Date), $i, (Format-Pad $s.Pad))
        $last[$i] = $s
    }
    Start-Sleep -Milliseconds $IntervalMs
}
