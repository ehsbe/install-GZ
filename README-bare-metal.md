# Installation eines Bare Metal Servers/Desktops

Im Prinzip funktioniert alles analog wie bei [strato-kvm](../../../strato-kvm) dokumentiert.

## Plan

Wir starten den Live-Server direkt via PXE-Boot (netboot) oder alternativ vom USB-Stick, nutzen dessen Installprogramm um die Installations-Umgebung (Tastatur, Netzwerk und Dienste) zu konfigurieren und brechen dann wieder bei der Speicher/Dateisystem-Konfiguration ab. Ab da machen wir wieder per Kommandozeile (shell) händisch weiter und schließen die Installation ab.

## Vorbereitung

### Bootmedium / DHCP

Da wir aber einen eigenen DHCP-Server bzw. DHCP-Relay im selben Subnetz haben, in dem die Maschine installiert werden soll, können wir direkt per PXE-Boot den Live-Server starten. D.h. die ganze Vorbereitung hier ist die Konfiguration des DHCP-Relays bzw. -Servers, was in TBD [00_dhcp-setup.md](./00_dhcp-setup.md) beschrieben wird. Alternativ könnte man auch kernel, miniroot und optional das Live-Server CD image auf nen USB-Stick packen und von dort booten, ist bei ner remote Installation aber u.U. schwierig.

Handelt es sich um eine remote Installation, schalten wir den Server via Board Management Controler (BMC) an und verbinden uns zur textbasierten Konsole des Servers. I.d.R. funktioniert das via SerialOverLAN (SOL) mit sowas wie:

```sh
ipmitool -I lanplus -H ${BMC_IP} -U ${BMC_USER} -E -e ^ chassis power on
ipmitool -I lanplus -H ${BMC_IP} -U ${BMC_USER} -E -e ^ sol activate
# Zur Trennung der Verbindung die Tastenfolge <ENTER> ^ . verwenden.
```

Server mit modernem BMC bieten inzwischen auch via Web KVM-Dienste und eine Management-WebUI an, d.h. wenn man sich im Browser zu `http://${BMC_IP}/` verbindet, kann man sich einloggen und findet dort irgendwo sowas wie `Settings | Others | Power Control` über die der Server eingeschaltet werden kann. Optional kann man auch die grafische Konsole via Web unter `Remote Control | Launch H5Viewer` starten (ist IMHO aber weniger nützlich als die textbasierte), was hilfreich ist, wenn der Server per default nicht die Konsole zum COM1- bzw. SOL-Port umleitet.


### BIOS Setup

#### Pflicht

Damit man die Kiste ordentlich benutzen kann, sind oftmals noch ein paar zusätzliche Einstellungen notwendig.

- Advanced
	- Serial Port Console Redirection
		- Console Redirection: Enable
		- Console Redirection Settings: VT100Plus, 115200, N, 1, None

Damit wird die textbasierte Konsole automatisch auf COM1 Port 1 (serieller Port)bzw. an den SeriellOverLAN-Port umgeleitet. Das ist i.d.R. sinnvoll für Server, bei Desktops und Laptops eher nicht (die meist auch gar kein BMC oder COM-Port mehr haben).

- Boot
	- Quiet Boot: Disabled

Wir wollen was sehen, wenn die Maschine hochfährt, insbesondere was sie erkannt hat bzw. falls der Bootvorgang hängt, wie weit das BIOS gekommen ist. Ist das aktiviert, sieht man nur das Hersteller-Logo (auf der Textkonsole oftmals gar nichts) bis dann das BIOS das Grundsystem initialisiert hat - und das kann bei Servern mit viel Hardware schon mal paar Minuten dauern.


#### Optional

Zwecks Optimierung:

- Advanced
	- USB Configuration
		- Legacy USB Support: Disable
		- XHCI Hand-off: Disabled
		- Port 60/64 Emulation: Disable

Alter USB Quark, den zumindest Linux nicht braucht.

- Advanced
	- PCI Subsystem Settings
		- PCI Devices Common Settings:
			- Above 4G Decoding: Enabled
			- SR-IOV Support: Enabled
			- Re-Size BAR Support: Enable

Alles kein muß, aber `Above 4G Decoding` sollte man schon aktivieren. Im Zweifel einfach mal ChatGPT fragen ;-) .

- AMD CBS
	- CPU Common Options
		- Performance
			- SMT Control: Enable

Das ist wichtig - aktiviert das sogenannte Hyperthreading (bei Intel/AMD also 2 Befehlswarteschlangen mit der zugehörigen Peripherie). Inzwischen bringt die Deaktivierung nur noch für sehr wenige, direkt auf dauerhaft paralleles Rechnen ausgerichtete Arbeitslasten minimal mehr Leistung, da etwas overhead wegfällt.

- AMD CBS
	- CPU Common Options
		- Local APIC Mode: x2APIC

Moderne Betriebssysteme sollten das können. Hat man nur sehr wenige PCI-Geräte etc., kann man auch den default eingestellt lassen. x2APIC braucht dann aber das IOMMU aktiviert.

- AMD CBS
	- CPU Common Options
		- Core Watchdog
			- Core Watchdog Timer Enable: Auto

Wenn man Kisten hat, die sich aufgrund von irgendwelchen Race-Conditions öfters festfahren bzw. aufgrund extensiven Swappings nicht mehr reagieren, kann man das aktivieren. Wenn der Watchdog-Treiber des Betriebssystems in der eingestellten Periode kein Hartbeat alias Ping geschickt hat, wird der entsprechende event ausgelöst und das System neugestartet (reset). Das während der Installation zu aktivieren ist ergo eine schlechte Idee.

- AMD CBS
	- DF Common Options
		- Memory Addressing
			- NUMA nodes per socket: NPS1

Je CPU ein Speicherblock, d.h. alle DIMMs mit direkter Verbindung zum CPU-Socket bilden einen Block. Für confidential computing macht es ggf. Sinn, das noch weiter runterzubrechen (NPS4 => 4 Blöcke/Socket), für Mehrzweck-Kisten mit wechselnden, unterschiedlichen workloads und speziellen Anforderungen bringt's meist nix. Defaulteinstellung ist meist Auto bzw. NPS0, dann addressiert die Speichersteuerung den RAM abwechselnd über die Sockets hinweg.

- AMD CBS
	- NBIO Common Options
		- IOMMU/Security
			- IOMMU: Enabled

Schadet nicht. Erforderlich, wenn Local APIC Mode: x2APIC gesetzt ist.

- AMD CBS
	- FCH Common Options
		- Ac Power Loss Options
			- Ac Loss Control: Last State

Ist eigentlich immer smart, in den Zustand zu gehen, in dem sich die Machine vor dem Stromausfall befand.

- Server Mgmt
	- System Event Log
		- SEL Components: Enabled
		- When SEL is Full: Delete Oldest Record

SEL sollte immer aktiviert sein, so daß man auch ein OS unabhängiges, eigenständiges Log für Ereignisse wie Ausfall eines Gerätes, etc. hat. Der Platz für das Log ist aber relativ klein (meist passen nur ca. 100 Events rein).
Per default wird wenn voll nix mehr geschrieben. Die Option, wenn voll dann alle Löschen ist wenig sinnvoll, da wir dann definitiv auch die nicht soweit zurückliegenden verlieren würden. Ergo macht das Überschreiben des ältesten Records bei Platznot am meisten Sinn. BTW: Das Log kann man sich via BMC-Management UI via Web oder via CLI mit folgendem Befehl ansehen:

```sh
ipmitool -I lanplus -H ${BMC_IP} -U ${BMC_USER} sel elist
```

- Boot
	- FIXED BOOT ORDER Priorities
		- Boot Option #1: Hard Disk
		- Boot Option #2: Network:UEFI: PXE IPv4 ...
		- Boot Option #3: UEFI AP:UEFI: Built-in EFI Shell
		- Boot Option #4
		- Boot Option #5

Zumindest für einen Server brauchen wir nur diese. Das die sich meist irgendwo in nem RZ befinden, will man da nicht wirklich jedes Mal hinreinen und nen Stick reinstecken oder CD/DVD anschließen (CD/DVD haben die meist nicht). Wozu auch, wir haben ja Netz ;-).

Und das Finale:

- Save & Exit
	- Save Changes
		- Save configuration? Yes
	- Boot Override
		- UEFI: PXE IPv4 ...  \<ENTER>

Damit sollte nun die Maschine via ausgewählter Netzwerkkarte booten.

### Boot

Wie im DHCP-Setup beschrieben basiert unser Preboot eXecution Environment (PXE) Setup auf PXELINUX, das uns das Menu präsentiert, in dem wir den passenden Live-Server auswählen. Das hochfahrende System startet automatisch den Live-Installer. Da geht's nun weiter wie im Kapitel **Installation : Die manuelle Installation** der [strato-kvm/README.md](../../../strato-kvm/README.md) beschrieben.

> [!TIP]
> Falls man im Textmode (aus der Ferne) arbeitet, wird als erster Dialog des Installers evtl. noch der nachfolgende Dialog gezeigt. Dort `rich mode` auswählen. Wenn es wider Erwarten zuviel Zeichensalat gibt, einfach das ganze nochmal und bei `basic` bleiben.

```text
================================================================================
  Serial                                                              [ Help ]
================================================================================

  As the installer is running on a serial console, it has started in basic
  mode, using only the ASCII character set and black and white colours.

  If you are connecting from a terminal emulator such as gnome-terminal that
  supports unicode and rich colours you can switch to "rich mode" which uses
  unicode, colours and supports many languages.

  You can also connect to the installer over the network via SSH, which will
  allow use of rich mode.

                          [ Continue in rich mode  > ]
                          [ Continue in basic mode > ]
                          [ View SSH instructions    ]

```


## Installation

Wie gesagt, alles analog [strato-kvm/README.md](../../../strato-kvm/README.md#Installation), also erstmal im Installer das laufendes Betriebssystem konfigurieren. Sind wir bei der `Storage configuration` angekommen, gehen wir ebenfalls wieder mit _Strg+Z_ auf die Kommandozeile über und machen mit der manuellen Installation weiter.

**Bevor** wir dann aber das `010_bootstrap-ubuntu.sh` starten und Linux damit auf dem gewählten Datenträger installieren, müssen wir disen noch vorbereiten.

Dazu installieren wir die notwendigen Shells (ksh93 ist wichtig), legen ein inventory für die Maschine an, wobei als Seiteneffekt gleich noch die Tools in der Laufzeit-Umgebung installiert werden, die wir gut gebrauchen können (das ganze als User root):

```sh
./000_shells.sh
./001_inventory.sh
tar xzf /tmp/inventory.tar.gz --exclude='rootfs'
```

### Blöckgrößen-Anpassung

Bevor wir die Platten partitionieren und mit einem Dateisystem versehen, sollte die logische Blockgröße der relevanten Datenträger geprüft werden. Sie sollte möglichst gleich der physischen Blockgröße sein. Seagate schickt z.B. viele Platten mit logischer Blockgröße 512 Byte (vermutlich weil Windoofs-NTFS nicht mehr kann) und phys. Blockgröße von 4096.
Um beide auf die gleiche Größe zu bringen, sollte dann erstmal eine Low-Level-Formatierung z.B. mittels `SeaChest_Format` aus den [SeachestTools](https://github.com/Seagate/openSeaChest) vorgenommen werden (Partitionierung und Daten darauf gehen dabei normalerweise flöten).

Allerdings sei hier bemerkt, daß für Platten, auf denen ein Betriebssystem installiert wird, eine Blockgröße von > 4096 Byte wenig sinnvoll ist, da anderenfalls zu viel Verschnitt anfällt (Dateien sind i.d.R. nicht ein vielfaches der Blockgröße groß).

Einen Überblick über potentielle Datenträger bekommen wir z.B. mit

```sh
# cat inventory/misc/lsscsi.out
[1:0:0:0]    enclosu BROADCOM RDK              00    -
[17:0:0:0]   enclosu BROADCOM RDK              00    -
[18:0:0:0]   enclosu BROADCOM RDK              00    -
[19:0:0:0]   enclosu BROADCOM RDK              00    -
[N:0:7:1]    disk    SAMSUNG MZWL6960HFJA-00AW7__1              /dev/nvme0n1
root@ubuntu-server:/#
```

Dort sollte dann der Datenträger auftauchen, auf dem wir Linux inklusive Bootmanager neu installieren wollen. Zur Überprüfung der Blockgrößen kann man dann z.B. `blockdev` und `sgdisk` verwenden. Beispiel:

```sh
# blockdev --getss /dev/nvme0n1
512
# blockdev --getpbsz /dev/nvme0n1
4096
# sgdisk -p /dev/nvme0n1
Creating new GPT entries in memory.
Disk /dev/nvme0n1: 1875385008 sectors, 894.3 GiB
Model: SAMSUNG MZWL6960HFJA-00AW7
Sector size (logical/physical): 512/4096 bytes
Disk identifier (GUID): 4C530328-B6A1-425F-969E-02FE20C351C0
Partition table holds up to 128 entries
Main partition table begins at sector 2 and ends at sector 33
First usable sector is 34, last usable sector is 1875384974
Partitions will be aligned on 2048-sector boundaries
Total free space is 1875384941 sectors (894.3 GiB)

Number  Start (sector)    End (sector)  Size       Code  Name
```

Um herauszubekommen, welche Blockgrößen unterstützt werden, kann man sich das ebenfalls wieder aus dem inventory raussuchen:

```sh
# egrep '^(LBA|nlbaf)' inventory/misc/nvme0n1-id-ns.txt
nlbaf   : 5
LBA Format  0 : Metadata Size: 0   bytes - Data Size: 512 bytes - Relative Performance: 0 Best (in use)
LBA Format  1 : Metadata Size: 8   bytes - Data Size: 512 bytes - Relative Performance: 0 Best
LBA Format  2 : Metadata Size: 0   bytes - Data Size: 4096 bytes - Relative Performance: 0 Best
LBA Format  3 : Metadata Size: 8   bytes - Data Size: 4096 bytes - Relative Performance: 0 Best
LBA Format  4 : Metadata Size: 16  bytes - Data Size: 4096 bytes - Relative Performance: 0 Best
LBA Format  5 : Metadata Size: 64  bytes - Data Size: 4096 bytes - Relative Performance: 0 Best
```

`nlbaf` zeigt uns das höchste LBA-Format an, das unterstützt wird. Da wir ZFS benutzen wollen, brauchen wir keinen Platz für Metadaten verschwenden. Ergo wählen wir das Format `2` für die Low-Level-Formatierung aus:

```sh
nvme format /dev/nvme0n1 --lbaf=2
```

Zum Abschluß noch die Checks - sollten beide die gleiche Zahl ausgeben:

```sh
blockdev --getss /dev/nvme0n1
blockdev --getpbsz /dev/nvme0n1
# alternativ
sgdisk -p /dev/nvme0n1 |grep ^Sector
```

### Partitionierung

Zur Partitionierung holen wir unser Script, das eigens für diesen Zweck geschrieben wurde (Hilfe gibt's wie üblich mit Option `-h`).

```sh
./ubuntu-part.sh -e -z /dev/nvme0n1
```

> [!NOTE]
> Das `ubuntu-part.sh` Skript benutzt die ksh93. In den Versionen nach focal bzw. 2012-08-01 ist zwar viele gefixt worden, aber auch ein paar bugs dazu gekommen. Wenn das Skript nicht mit einem core dump abbricht, alles gut. Ansonsten einfach ein `ksh93ok ` for den Befehl setzen (Skript also mit der funktionierenden Version ausführen lassen).
>
> Wer ganz sicher gehen will, sollte sich am Ende immer das Script zum Repartionieren und Filesystem anlegen ausgeben lassen und dann nach Bedarf ausführen.

```sh
./010_bootstrap-ubuntu.sh -g -p /dev/nvme0n1p2
```
