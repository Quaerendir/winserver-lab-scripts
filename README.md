# winserver-lab-scripts

PowerShell utilities for Windows Server lab boxes, focused on the pain of
running consumer hardware drivers (mainly AMD) on Server SKUs.

---

## English

### What's in here

| Script | Purpose |
|--------|---------|
| `Invoke-ServerAsClient.ps1` | Temporarily spoof Windows Server as Windows 11 Pro in the registry so installers that refuse Server SKU will proceed. Pauses, waits for you to finish installing, then restores original values. |
| `Get-AMDDiagnostics.ps1` | Dumps a structured diagnostic report: display adapters, devices with errors, unknown/phantom devices, installed AMD driver packages, AMD services, and system product info. |
| `Remove-AMDDriverCruft.ps1` | Cleans out leftover AMD driver packages and phantom devices after transplanting a Windows install between different AMD hardware generations. |

### Why these exist

The common scenario: you run a Windows Server install on consumer hardware
(mini-PC, homelab, whatever) and hit one of these walls:

- AMD Adrenaline installer refuses because the OS is Server SKU
- A Windows install moved between machines leaves old driver packages that
  conflict with new hardware (e.g. Cezanne APU drivers trying to bind to a
  Hawk Point APU)
- Something is in an error state and you need to see the full picture before
  deciding what to do

The scripts were born out of exactly this kind of debugging on a Minisforum
AI X1 (Ryzen 7 255 / Radeon 780M) running Windows Server 2025.

### Typical workflow

After transplanting a Windows install to new AMD hardware, or when drivers
are in a mess:

```powershell
# 1. See what's going on
.\Get-AMDDiagnostics.ps1

# 2. Clean up leftover cruft (dry run first!)
.\Remove-AMDDriverCruft.ps1 -DryRun
.\Remove-AMDDriverCruft.ps1

# 3. Reboot
Restart-Computer

# 4. Spoof Server as Client, install AMD driver package, then restore
.\Invoke-ServerAsClient.ps1
#    -> script pauses
#    -> run AMD Auto-Detect Tool or chipset/Adrenaline installer in another window
#    -> press ENTER when done
#    -> script restores original Server values
#    -> reboot when prompted

# 5. Verify
.\Get-AMDDiagnostics.ps1
```

### Important caveats

The `Invoke-ServerAsClient.ps1` script fools user-mode installers by editing
registry values. This is usually enough for chipset drivers, audio, USB, and
similar components. **However**, kernel-mode drivers (most notably the AMD
display driver `amdkmdag.sys`) may perform their own OS checks via
`NtQuerySystemInformation` that are not affected by registry edits. In
practice this means display drivers on Windows Server often still won't
install cleanly, even with this trick. See Known Issues below.

**Never reboot while the registry is in Client state.** Restore first,
reboot second. A reboot in the Client state risks breaking Windows
activation, disabling Server roles, or corrupting service configuration.

### Requirements

- Windows Server 2019 / 2022 / 2025 (tested on 2025)
- PowerShell 5.1 or newer (7.x works fine)
- Administrator privileges

### Known issues

- **AMD display driver on Windows Server 2025**: the registry spoof is not
  always sufficient. The AMD kernel-mode driver has additional OS
  enforcement. Possible workarounds:
  - Manual INF install via Device Manager after extracting the driver package
  - Editing the INF to remove NT decoration tags and disabling driver
    signature enforcement (`bcdedit /set testsigning on`)
  - Using an older non-DCH Adrenaline release (may lack support for newer
    hardware IDs)
- `Get-WindowsEdition` and some WMI queries may show inconsistent state
  while the registry is in Client mode. This is cosmetic and does not affect
  functionality as long as you restore before rebooting.

### License

MIT. See `LICENSE`.

### Contributing

Scripts born from a specific set of homelab frustrations. PRs welcome if
you've hit a related edge case and have a fix or addition.

---

## Polski

### Co tu jest

| Skrypt | Do czego |
|--------|----------|
| `Invoke-ServerAsClient.ps1` | Tymczasowo udaje w rejestrze że Windows Server to Windows 11 Pro, żeby przejść przez instalatory które odmawiają pracy na Server SKU. Robi pauzę, czeka aż skończysz instalację, przywraca oryginalne wartości. |
| `Get-AMDDiagnostics.ps1` | Generuje strukturalny raport diagnostyczny: karty graficzne, urządzenia z błędami, unknown/phantom devices, zainstalowane paczki sterowników AMD, services AMD, informacje o systemie. |
| `Remove-AMDDriverCruft.ps1` | Usuwa pozostałości po starych sterownikach AMD i phantom devices, po przeniesieniu instalki Windows między różnymi generacjami hardware AMD. |

### Po co to powstało

Klasyczny scenariusz: odpalasz Windows Server na konsumenckim hardware
(mini-PC, homelab, cokolwiek) i walisz głową w jeden z tych murów:

- Instalator AMD Adrenaline odmawia bo OS to Server SKU
- Przeniosłeś instalkę Windows między maszynami i zostały stare paczki
  sterowników które gryzą się z nowym hardware (np. sterowniki z Cezanne APU
  próbujące się związać do Hawk Point APU)
- Coś jest w stanie błędu i chcesz zobaczyć cały obraz zanim podejmiesz
  decyzję co dalej

Skrypty powstały z dokładnie takiej sesji debugowania na Minisforum AI X1
(Ryzen 7 255 / Radeon 780M) pod Windows Server 2025.

### Typowy workflow

Po przeniesieniu instalki Windows na nowe AMD hardware, albo gdy sterowniki
są w bałaganie:

```powershell
# 1. Zobacz co się dzieje
.\Get-AMDDiagnostics.ps1

# 2. Wyczyść stary cruft (najpierw dry run!)
.\Remove-AMDDriverCruft.ps1 -DryRun
.\Remove-AMDDriverCruft.ps1

# 3. Reboot
Restart-Computer

# 4. Udaj Server jako Client, zainstaluj AMD, przywróć
.\Invoke-ServerAsClient.ps1
#    -> skrypt robi pauzę
#    -> w innym oknie odpal AMD Auto-Detect Tool albo chipset/Adrenaline installer
#    -> wciśnij ENTER gdy skończysz
#    -> skrypt przywraca oryginalne wartości Server
#    -> reboot gdy poprosi

# 5. Weryfikacja
.\Get-AMDDiagnostics.ps1
```

### Ważne zastrzeżenia

Skrypt `Invoke-ServerAsClient.ps1` oszukuje instalatory user-mode poprzez
modyfikację rejestru. To zwykle wystarcza dla sterowników chipset, audio,
USB i podobnych komponentów. **Natomiast** sterowniki kernel-mode (głównie
display driver AMD `amdkmdag.sys`) wykonują własne sprawdzenia OS przez
`NtQuerySystemInformation`, na które modyfikacja rejestru nie wpływa. W
praktyce oznacza to że display drivery na Windows Server często i tak się
nie zainstalują czysto, nawet z tym trickiem. Zobacz sekcję Known Issues.

**Nigdy nie rebootuj gdy rejestr jest w stanie Client.** Najpierw przywróć,
potem reboot. Reboot w stanie Client ryzykuje utratą aktywacji Windows,
wyłączeniem Server roles albo uszkodzeniem konfiguracji services.

### Wymagania

- Windows Server 2019 / 2022 / 2025 (testowane na 2025)
- PowerShell 5.1 lub nowszy (7.x działa bez problemu)
- Uprawnienia Administrator

### Znane problemy

- **AMD display driver na Windows Server 2025**: modyfikacja rejestru nie
  zawsze wystarcza. Kernel-mode driver AMD ma dodatkowe walidacje OS.
  Możliwe workaroundy:
  - Ręczna instalacja INF przez Device Manager po rozpakowaniu paczki
  - Edycja INF usuwając NT decoration tags i wyłączenie driver signature
    enforcement (`bcdedit /set testsigning on`)
  - Użycie starszego non-DCH Adrenaline (może nie wspierać nowszych
    hardware ID)
- `Get-WindowsEdition` i niektóre zapytania WMI mogą pokazywać niespójny
  stan gdy rejestr jest w trybie Client. Jest to kosmetyczne i nie wpływa
  na funkcjonalność pod warunkiem że przywrócisz wartości przed rebootem.

### Licencja

MIT. Zobacz `LICENSE`.

### Contributing

Skrypty powstały z konkretnego zestawu frustracji homelabowych. PR-y mile
widziane jeśli trafiłeś na podobny edge case i masz fix albo rozszerzenie.
