# Edifier Speaker BLE Control Protocol Specification

> **Source**: Documented from **Edifier Connect v8.5.5** (`com.edifier.lib_edifier_device.*`, `com.edifier.product_connect.*`, `com.edifier.lib_base.handler.CommandParserHelper`) and **live hardware-verified** against an **EDIFIER N300 (`N300-26版` / Global M60)** over Windows WinRT BLE GATT (synthetic example BLE MAC `AA:BB:CC:DD:EE:01`, firmware `1.0.0`).
>
> **Companion Files**:
> - Speaker catalog (all 63 BLE speakers + verified HTTP 200 PNG URLs): `docs/protocol/speakers_catalog.json`
> - Bundled official Hi-Res certification badges: `assets/icons/hires/`

---

## 1. BLE Discovery, Advertisement & GATT Profile

### 1.1 Advertisement Identification (Live-Verified)

Edifier BLE speakers advertise:
- **Local Name**: Typically `EDIFIER BLE` (or model name on older SKUs).
- **Manufacturer Specific Data**: Bluetooth SIG Company ID **`0x07E0`** (Edifier).
  - Example from N300: `0x07E0: AA BB CC DD EE 02 02 00`
  - Bytes `[0..5]`: Classic Bluetooth (BR/EDR) MAC address (e.g. `AA:BB:CC:DD:EE:02`), which typically differs by one byte from the BLE Public MAC (e.g. `AA:BB:CC:DD:EE:01`).
  - Bytes `[6..7]`: Device/protocol flags (`02 00` = Protocol V2).
- **16-bit Service UUID** (`ProductSearchUuid`): `0000XXXX-0000-1000-8000-00805f9b34fb`
  - N300-26版 (`id=607`, live desk speaker): `00009503-0000-1000-8000-00805f9b34fb` (`0x9503`)
  - N300 original (`id=363`): `00007e00-0000-1000-8000-00805f9b34fb` (`0x7E00`)
  - Full 63-speaker UUID mapping is in `speakers_catalog.json`.

### 1.2 GATT Services & Characteristics (Live-Verified)

All 63 Edifier BLE speakers in `products_release.json` share the same 128-bit Edifier GATT base UUID family:

| Role | UUID | Live N300 Properties | Notes |
|---|---|---|---|
| **Control Service** | `4809{XXXX}-1a48-11e9-ab14-d663bd873d93` | Primary Service | For N300-26版: `48099503-1a48-11e9-ab14-d663bd873d93`. Older models have `XXXX = searchUuid16 + 1` (e.g. `7e00` -> `7e01`); newer models match directly (`9503` -> `9503`). |
| **Notify / Read** | `48090001-1a48-11e9-ab14-d663bd873d93` | `Read, Notify` | Subscribe to CCCD (`00002902-0000-1000-8000-00805f9b34fb` = `0x01 0x00`) immediately after service discovery. |
| **Write** | `48090002-1a48-11e9-ab14-d663bd873d93` | `WriteWithoutResponse, Write` | Both write modes are exposed; `WriteWithResponse` is live-verified reliable on Windows WinRT & N300. |

**Transport & MTU Notes (APK + Live-Verified)**:
- On Windows WinRT, `GattSession.MaxPduSize` negotiates to **200 bytes** upon CCCD subscribe on the N300 (fits full 26-byte Custom EQ responses in a single notification).
- On platforms stuck at default ATT MTU 23 (20-byte payload), chunk outbound TX frames into `mtu - 3` byte slices and reassemble inbound RX notifications via a stream buffer.
- **Disconnect hygiene**: Always unsubscribe CCCD (`0x00 0x00`) and dispose the GATT service/session/device on exit so the N300 immediately resumes BLE advertising.

---

## 2. Packet Framing, Checksum, Encryption & Firmware Quirks

### 2.1 Protocol Version 2 (Default for N300 & Nearly All Speakers) — **Live-Verified**

Used whenever `<protocol-version>2</protocol-version>` (or omitted, since `CommandManager` defaults to V2).

#### TX Frame (Host -> Speaker)
```
Byte:   0       1         2       3       4       5 .. 5+N-1    5+N
      [0xAA] [appCode] [cmd]  [lenHi] [lenLo]   [...payload...] [crc8]
```
- `0xAA`: TX magic header (`CommandHeaderCode.SendHeader`).
- `appCode`:
  - `0xEC`: Standard Edifier Connect command set (almost all commands).
  - `0xED`: Extended Edifier Connect command set (Sub-Out `0x13`/`0x14`, Power Saving `0x06`/`0x07`, Equal Loudness `0x18`/`0x19`).
  - `0x06`: Charging case commands (TWS earbuds only).
- `cmd`: 1-byte unsigned command index (`0x00..0xFF`).
- `lenHi, lenLo`: 16-bit **big-endian** unsigned byte length of `payload` (`0x00 0x00` for empty query).
- `payload`: `N` bytes (encrypted if `encryptionMethod != 0`).
- `crc8`: 1-byte unsigned arithmetic sum of **all preceding bytes** modulo 256:
  ```dart
  int crc8 = frame.sublist(0, 5 + payload.length).fold(0, (a, b) => (a + b) & 0xFF);
  ```

**Example TX** (`0xD8` device function query, empty payload):
`AA EC D8 00 00 6E` -> `(0xAA + 0xEC + 0xD8 + 0x00 + 0x00) & 0xFF = 0x26E & 0xFF = 0x6E`.

#### RX Frame (Speaker -> Host)
```
Byte:   0          1         2       3       4       5 .. 5+N-1    5+N
      [0xBB/0xCC] [appCode] [cmd]  [lenHi] [lenLo]   [...payload...] [crc8]
```
- `0xBB`: Standard V2 RX header (`ReceiveHeader`). `0xCC` (`ReceiveHeaderOld`) is also accepted by `CommandUnpackManager`.
- Total frame length = `6 + ((lenHi << 8) | lenLo)`.
- `crc8` = sum of all bytes `[0 .. total-2]` modulo 256.

#### CRITICAL LIVE-VERIFIED FIRMWARE QUIRK: 5-Byte Short ACK (`0x67` VolumeSet & Parser Guard)
> **WARNING FOR BLE IMPLEMENTATION**:
> On live **EDIFIER N300-26版 firmware `1.0.0`**, command **`0x67` (`VolumeSet`)** replies with a **5-byte malformed/short ACK** that **OMITS the 2-byte big-endian length field `00 01`**:
> ```
> TX: AA EC 67 00 01 0F 0D   (set volume to 15)
> RX: BB EC 67 01 0F         <-- 5 BYTES! [BB][EC][67][status=0x01][crc8=0x0F]
> ```
> Notice `(0xBB + 0xEC + 0x67 + 0x01) & 0xFF = 0x20F & 0xFF = 0x0F`!
> Note: Even Edifier Connect's own `CommandManager.checkDataLength` & `CommandUnpackManager.parseData` only expect standard `6 + len16` V2 frames; Android survives only because it checks per-notification packet length and discards malformed packets instead of blocking a byte stream.
>
> **Failure mode**: If a V2 stream reassembler naively reads bytes `[3..4]` (`0x01 0x0F`) as `payloadLen = 271`, it will **stall and swallow the next ~270 bytes** of valid notifications! (We observed this exact stall in our first probe pass before adding the short-ACK handler.)
>
> **Required Parser Guard**:
> 1. When a BLE notification chunk arrives and the stream buffer is empty (or at frame boundary), **generalize the 5-byte short-ACK check** to any standalone 5-byte `[0xBB][0xEC|0xED][cmd][status 0x00|0x01][crc8]` whose checksum matches `(b[0] + b[1] + b[2] + b[3]) & 0xFF == b[4]` (not only `0x67`!).
> 2. Also clear any incomplete partial frame in the reassembly buffer after a short idle timeout (e.g. **400 ms**) so no future firmware quirk can ever wedge the RX stream.

### 2.2 Protocol Version 1 (Legacy Fallback, `<protocol-version>1</protocol-version>`) — **APK-Derived**

```
TX: [0xAA] [len = payload.length + 1] [cmd] [...payload...] [crc16Hi] [crc16Lo]
RX: [0xBB/0xCC] [len = payload.length + 1] [cmd] [...payload...] [crc16Hi] [crc16Lo]
```
- `crc16 = (0x2019 + sum(all bytes before crc16)) & 0xFFFF`, big-endian (`crc16Hi = (crc16 >> 8) & 0xFF`, `crc16Lo = crc16 & 0xFF`).
- Total frame length = `2 + len + 2`.

### 2.3 Payload Encryption (`CommandCryptUtil`) — **APK-Derived**

- `encryptionMethod == 0` (**N300 & 62/63 speakers**): No encryption (plaintext payload).
- `encryptionMethod == 16` (`0x10`, used by **S3000MKII `id=159`**): XOR every byte of **`payload` ONLY** (not header, not length, not CRC) with `0xA5` **before** computing TX `crc8` and **after** verifying RX `crc8`.

---

## 3. Device Capability Discovery (`0xD8`)

Send `AA EC D8 00 00 6E` immediately after connecting and subscribing to notifications. The device returns a variable-length capability bitmap (`24` bytes on live N300-26版; up to `31+` bytes on newer models).

### Live N300-26版 (`1.0.0`) `0xD8` Response Breakdown
```
RX: BB EC D8 00 18 00 00 01 05 01 01 01 00 00 00 01 01 0A 13 01 00 00 20 00 03 04 30 01 00 18
Payload (24 bytes): 00 00 01 05 01 01 01 00 00 00 01 01 0A 13 01 00 00 20 00 03 04 30 01 00
```

| Byte | Live N300 | Bit / Value Meaning (`D8Bean`) | N300 Decoded |
|---|---|---|---|
| `b[0]` | `0x00` | bit7=TWS, bit6=peer, bit5=R-channel, bits0..3=ANC mode | Non-TWS, No ANC |
| `b[1]` | `0x00` | Battery reporting support | AC powered (no battery) |
| `b[2]` | `0x01` | Supports BT Name Query (`0xC9`) | Yes |
| `b[3]` | `0x05` | Supports BT Name Set (`0xCA`), tier `5` -> **30 UTF-8 bytes max**, takes effect on reboot (`getBleRenameReboot=true`) | Yes (max 30B UTF-8) |
| `b[4]` | `0x01` | Supports device data report | Yes |
| `b[5]` | `0x01` | Supports Firmware Version Query (`0xC6`) | Yes |
| `b[6]` | `0x01` | Supports Disconnect A2DP (`0xCD`) | Yes |
| `b[7]` | `0x00` | Supports Enter Pairing (`0xCF`) (`PatchManager.patchRepair` does NOT override N300 `9503`/`7e00`) | **No (HIDDEN in Edifier Connect)** |
| `b[8]` | `0x00` | Supports No-Audio Auto-Power-Off (`0xD7`/`0xD6`) | **No (confirmed silent on `0xD7`)** |
| `b[9]` | `0x00` | Timed Sleep Timer (`0xD3`/`0xD1`/`0xD2`) | **No (HIDDEN in Edifier Connect; `0xD3` returns `00 00` firmware stub)** |
| `b[10]` | `0x01` | Supports Power Off (`0xCE`) | Yes (destructive — confirm dialog if exposed) |
| `b[11]` | `0x01` | Has online user manual | Yes |
| `b[12]` | `0x0A` | bit1=Android BLE OTA, bit3=iOS BLE OTA | BLE OTA supported (out of scope) |
| `b[13]` | `0x13` (19) | **EQ Group Index** (`ProtocolConfigurations.getEQ(19)`) | **Group 19**: Music / Monitor / Game / Movie / DIY |
| `b[14]` | `0x01` | Skin / UI theme variant (uses `CommandParserHelper.getSpeakerSettings`) | 1 |
| `b[15]` | `0x00` | Shake control | No |
| `b[16]` | `0x00` | Tap control (`0xF0`/`0xF1`) | No |
| `b[17]` | `0x20` | bit0 (`0x01`)=legacyLED, bit1 (`0x02`)=legacyBeepSwitch, bit2 (`0x04`)=inEarDetection, bit3 (`0x08`)=tapSensitivity, **bit4 (`0x10`)=beepVolume (`0x05`/`0x06`)**, **bit5 (`0x20`)=factoryReset (`0x07`)**, bit6 (`0x40`)=gameMode, bit7 (`0x80`)=boxBattery | **Factory Reset ONLY** (legacy LED/beep/prompt-tone-volume are ALL `0`!) |
| `b[18]` | `0x00` | bit1=LHDC, bit2=legacyLDAC (`0x48`), bit6=clearPair (`0xC7`), bit7=lightColor | **No (all `0`)** |
| `b[19]` | `0x03` | **bit0 (`0x01`)=InputSource (`0x61`/`0x62`)**, **bit1 (`0x02`)=Volume (`0x66`/`0x67`)**, bit3=ambLightTimer, bit7=ambLight | **Input Source + Volume** |
| `b[20]` | `0x04` | bit1=promptToneLang, **bit2 (`0x04`)=Hi-Res badge**, bit7 (`0x80`)=multipoint (1-to-2, `0x7C`/`0x7D`) | **Hi-Res badge ONLY** (Multipoint is `0`, `0x7C` returns `00 00` stub) |
| `b[21]` | `0x30` | **bit4 (`0x10`)=SmartLight (`0x84`/`0x85`)**, **bit5 (`0x20`)=DevicePromptTone (`0x86`/`0x87`)** | **Touch Panel Smart Light (Group 3) + Prompt Tone (GI02)** |
| `b[22]` | `0x01` | **bit0 (`0x01`)=HD Audio Codec (`0x91`/`0x92`)**, bit6=pairingRecord (`0xAD`) | **LDAC 48k/96k control (`0x91`/`0x92`, Group 15)** |
| `b[23]` | `0x00` | bit0 (`0x01`)=energySaving (`0xB1`/`0xB2`), bit4=lineHiRes, bit7 (`0x80`)=soundChannel (`0xBB`/`0xBC`) | **No (all `0` — HIDDEN in Edifier Connect; `0xB1`=`00` & `0xBB`=`01 01` are firmware stubs!)** |
| `b[25]` | *(absent)* | bit1=bassVolume (`0xBE`/`0xBF`), bit4=eqTips | **No (byte absent on 24B N300 `0xD8`)** |
| `b[26]` | *(absent)* | bit5 (`0x20`)=powerOnVolMemory (`0x1B`/`0x1C`) | **No (byte absent; `0x1B`=`00 00` is a firmware stub!)** |
| `b[28]` | *(absent)* | bit4=subOut (`0xED 0x13`/`0x14`) | **No (byte absent)** |
| `b[29]` | *(absent)* | bit7=equalLoudness (`0xED 0x18`/`0x19`) | **No (byte absent)** |

> **CRITICAL RULE — `0xD8` IS AUTHORITATIVE (NEVER GATE ON STUB READ REPLIES!)**:
> Edifier Connect (`CommandParserHelper.getSpeakerSettings`) gates EVERY settings item strictly on `0xD8` bits. The N300-26版 firmware still answers read queries for several disabled opcodes with zero/default stub bytes (`0xD3 -> 00 00`, `0xB1 -> 00`, `0x1B -> 00 00`, `0x7C -> 00 00`, `0xBB -> 01 01`) even though `0xD8` marks all five unsupported (`0` or absent). Apps MUST gate UI strictly on `0xD8` and MUST NOT infer feature support from a non-empty query reply!

---

## 4. Command Reference (TX & RX Schemas)

All frames below assume **Protocol V2** (`0xAA [app] [cmd] [lenHi] [lenLo] [payload] [crc8]`).

### 4.1 Device Identity & Metadata

| Command | App / Cmd | TX Payload | RX Payload | Verification |
|---|---|---|---|---|
| **Capability Bitmap** | `0xEC 0xD8` | *(empty)* | `24..31` bytes (`D8Bean`) | **Live-Verified (N300)** |
| **Firmware Version** | `0xEC 0xC6` | *(empty)* | `N` bytes joined with `.` (unsigned decimals). Example `01 00 00` -> `"1.0.0"` | **Live-Verified (N300)** |
| **Classic BT MAC** | `0xEC 0xC8` | *(empty)* | 6 raw MAC bytes. Example `AA BB CC DD EE 02` -> `"AA:BB:CC:DD:EE:02"` | **Live-Verified (N300)** |
| **BT Name Query** | `0xEC 0xC9` | *(empty)* | UTF-8 string bytes. Example `"EDIFIER N300"` | **Live-Verified (N300)** |
| **BT Name Set** | `0xEC 0xCA` | UTF-8 bytes of new name | `[status]` (`0x01` = success, `0x00` = fail) | APK-Derived |
| **A2DP State Query** | `0xEC 0xC3` | *(empty)* | `[state]` (live N300 returned `0x03`) | **Live-Verified (N300)** |
| **Device State / Battery** | `0xEC 0xF2` | *(empty)* | Battery/online state for battery speakers (`[mode, bat1, bat2, ...]`). Silent on AC-only N300. | APK-Derived (N300 silent) |

### 4.2 Volume & Mute Control

| Command | App / Cmd | TX Payload | RX Payload | Verification |
|---|---|---|---|---|
| **Volume Query** | `0xEC 0x66` | *(empty)* | **`[maxVolume, currentVolume]`** (min is always `0`!). Live N300: `10 10` -> **`max = 16`, `current = 16`**. | **Live-Verified (N300)** |
| **Volume Set** | `0xEC 0x67` | **`[targetVolume]`** (`0..maxVolume`) | Standard V2: `[0x01]` (7B frame). **Live N300-26版 Quirk**: returns 5-byte short ACK **`BB EC 67 01 0F`**! | **Live-Verified (N300: 16->15->16)** |

> **Mute Strategy (Verified in `CommandIndex` & `SpeakerHomeViewModel`)**:
> The Edifier speaker BLE protocol has **NO dedicated Mute command**. Mute in Timbre is implemented in software by caching `lastNonZeroVolume`, sending `0x67 [0x00]` to mute, and restoring `0x67 [lastNonZeroVolume]` to unmute.
> **Important**: `payload[0]` of `0x66` is **`maxVolume`**, and `payload[1]` is **`currentVolume`** (NOT the other way around!). Always read `maxVolume` dynamically from `0x66` (e.g. N300 is `0..16`; other speakers may use `0..30`, `0..32`, or `0..100`).

### 4.3 Input Source Switching

| Command | App / Cmd | TX Payload | RX Payload | Verification |
|---|---|---|---|---|
| **Input Source Query** | `0xEC 0x61` | *(empty)* | `[groupIndex, currentValue]` (optionally + `[audioChGroup, audioChIndex]` if 4 bytes). Live N300: `0F 02` -> **Group 15, value 2 (USB Audio)**. | **Live-Verified (N300)** |
| **Input Source Set** | `0xEC 0x62` | `[groupIndex, targetValue]` (optionally + 2 audioCh bytes) | `[status]` (`0x01` = success) | APK-Derived |

#### N300 / M60 Input Source Table (`groupIndex = 15 / 0x0F`, Live-Verified)
| `value` | Name (EN) | Name (ZH) | Hi-Res | TX Frame (`0x62`) |
|---|---|---|---|---|
| `0x01` | Bluetooth | 蓝牙 | Wireless Hi-Res (LDAC) | `AA EC 62 00 02 0F 01 0A` |
| `0x02` | USB-C Audio | USB 声卡 | Wired Hi-Res | `AA EC 62 00 02 0F 02 0B` |
| `0x03` | AUX | AUX | Wired Hi-Res | `AA EC 62 00 02 0F 03 0C` |

#### Other Common Speaker Input Source Groups (`CommandParserHelper.getInputSource`, APK-Derived)
- **Group `0x01` (S3000MKII)**: `1=BT, 2=LineIn, 3=XLR, 4=USB, 5=OPT, 6=Coax`
- **Group `0x02` / `0x05`**: `1=BT, 2=AUX, 3=USB`
- **Group `0x03`**: `1=BT, 2=LineIn1, 3=LineIn2, 4=OPT, 5=Coax`
- **Group `0x06` (R1200BT) / `0x08`**: `1=BT, 2=LineIn1, 3=LineIn2`
- **Group `0x07`**: `1=BT, 2=AUX`
- **Group `0x09`**: `1=BT, 2=USB, 3=LineIn`
- **Group `0x0A` / `0x11` / `0x1E`**: `1=BT, 2=AUX, 3=USB, 4=AirPlay`
- **Group `0x0D`**: `1=BT, 2=USB, 3=AUX, 4=AirPlay`
- **Group `0x0E` (e25HD)**: `1=BT, 2=AUX, 3=OPT`
- **Group `0x10` (S880 MKII class)**: `1=USB, 2=LineIn1, 3=LineIn2, 4=BT, 5=OPT, 6=Coax`
- **Group `0x12` / `0x15`**: `1=BT, 2=USB, 3=TF Card`
- **Group `0x13`**: `1=BT, 2=USB, 3=AUX`
- **Group `0x16`**: `1=BT, 2=Coax, 3=AUX, 4=USB`
- **Group `0x19` (S201MKII)**: `1=BT, 2=LineIn, 3=Coax, 4=OPT, 5=USB`

### 4.4 EQ Preset Control

| Command | App / Cmd | TX Payload | RX Payload | Verification |
|---|---|---|---|---|
| **EQ Query** | `0xEC 0xD5` | *(empty)* | `[eqIndex]` (+ optional room-calibration bytes on MR3/MR5/Game) | **Live-Verified (N300)** |
| **EQ Set** | `0xEC 0xC4` | `[eqIndex]` (+ optional calibration bytes) | `[status]` (`0x01` = success). Live N300: `BB EC C4 00 01 01 6D` | **Live-Verified (N300: 0->1->0)** |

#### N300 / M60 EQ Group `19 (0x13)` (`0xD8` byte `b[13] = 0x13`, Live-Verified)
| `eqIndex` | `EqEnum` | Name (EN) | Name (ZH) | TX Frame (`0xC4`) |
|---|---|---|---|---|
| `0x00` | `Music` | Music | 音乐 | `AA EC C4 00 01 00 5B` |
| `0x01` | `Monitor` | Monitor | 监听 | `AA EC C4 00 01 01 5C` |
| `0x02` | `Game` | Game | 游戏 | `AA EC C4 00 01 02 5D` |
| `0x03` | `Movie` | Movie | 电影 | `AA EC C4 00 01 03 5E` |
| `0x04` | `Customized` | Custom / DIY | DIY | `AA EC C4 00 01 04 5F` |

*(Selected other speaker EQ groups from `ProtocolConfigurations.getEQ`: Group 12=`[Music, Game, Movie, DIY]`, Group 15=`[Music, Movie, Game, DIY]`, Group 18=`[Classic, Monitor, Game, Vocal, DIY]`, Group 21=`[Movie, Music, News, Game, DIY]`, Group 24=`[Classic, Dynamic, DIY]`, Group 26=`[Classic, Popular, Classical, Rock, Theater]`, Group 35=`[Classic, Popular, Classical, Rock, Theater, DIY]`.)*

### 4.5 Custom Multi-Band Parametric / Graphic EQ (`0x43`..`0x47`)

| Command | App / Cmd | TX Payload | RX Payload | Verification |
|---|---|---|---|---|
| **Custom EQ Query** | `0xEC 0x43` | *(empty)* | `[groupIndex, bandCount, ...bandRecords..., (optional 4B BE timestamp), (optional UTF-8 name)]` | **Live-Verified (N300)** |
| **Custom EQ Set (Single Band)** | `0xEC 0x44` | Band record bytes (4B for N300 Group 2; 6B for parametric groups) | `[status]` (`0x01` = success) | APK-Derived |
| **Custom EQ Reset** | `0xEC 0x45` | *(empty)* | `[status]` or full reset band payload | APK-Derived |
| **Custom EQ Switch (All Bands)** | `0xEC 0x46` | All band records + 4-byte BE timestamp + UTF-8 name | `[status]` or updated full Custom EQ payload | APK-Derived |
| **Custom EQ Name Set** | `0xEC 0x47` | 4-byte BE timestamp + UTF-8 name | `[status]` (`0x01` = success) | APK-Derived |

#### Band Record Encoding (`parseCustomEqFreqPoints` & `CommandPayloadManager.getCustomEqSet`)
- **4-Byte Graphic EQ Format** (`groupIndex` in `{2, 7, 12, 16, 17, 18}` — **used by N300 Group `0x02`**):
  ```
  [bandIndex:1B] [freqHzHi:1B] [freqHzLo:1B] [rawGain:1B]
  ```
  *(Groups 7 and 12 have 1 extra leading `eqSlotIndex` byte before band 0.)*
- **6-Byte Parametric EQ Format** (`groupIndex` in `{1, 3, 4, 5, 6, 8, 9, 10, 11, 13, 14, 15}`):
  ```
  [bandIndex:1B] [filterMode:1B (0=peaking, 1=fixed)] [freqHzHi:1B] [freqHzLo:1B] [rawGain:1B] [qTimes10:1B]
  ```
  - `Q = qTimes10 / 10.0` (typical range `0.7..2.0`, step `0.1`).
- **Gain Conversion Formula**:
  - `steps = (maxDb - minDb) / stepDb`
  - Standard groups (including **N300 Group 2**):
    - Decode: `gainDb = minDb + rawGain * stepDb`
    - Encode: `rawGain = ((gainDb - minDb) / stepDb).round()`
  - High-precision groups (`groupIndex` in `{5, 9}`): `rawGain` is multiplied by `5` (`gainDb = minDb + (rawGain / 5.0) * stepDb`).

#### Live-Verified N300 Custom EQ (`groupIndex = 2`, 6 Bands)
```
RX: BB EC 43 00 1A 02 06 00 00 3E 06 01 00 FA 06 02 03 E8 06 03 0F A0 06 04 1F 40 06 05 3E 80 06 2E
```
- `groupIndex = 0x02`, `bandCount = 0x06`, **fixed frequencies**, **no Q factor**
- **Gain Range**: **`-3.0 dB` to `+3.0 dB`** in **`0.5 dB` steps** (`rawGain` = `0..12`; **`0x06` = `0.0 dB`**)
- Bands:
  - Band `0`: `0x003E` = **62 Hz**, `rawGain = 0x06` (`0.0 dB`)
  - Band `1`: `0x00FA` = **250 Hz**, `rawGain = 0x06` (`0.0 dB`)
  - Band `2`: `0x03E8` = **1000 Hz**, `rawGain = 0x06` (`0.0 dB`)
  - Band `3`: `0x0FA0` = **4000 Hz**, `rawGain = 0x06` (`0.0 dB`)
  - Band `4`: `0x1F40` = **8000 Hz**, `rawGain = 0x06` (`0.0 dB`)
  - Band `5`: `0x3E80` = **16000 Hz**, `rawGain = 0x06` (`0.0 dB`)
- **Example `0x44` TX** (set Band 0 / 62 Hz to `+1.5 dB` -> `rawGain = 9 = 0x09`):
  - Payload: `00 00 3E 09`
  - Frame: `AA EC 44 00 04 00 00 3E 09 25`

### 4.6 Touch Panel / Smart Light & Motion Sensor (`0x84` / `0x85`) — **Live-Verified (N300)**

Controls the N300 top capacitive touch panel proximity wake light!

| Command | App / Cmd | TX Payload | RX Payload | Verification |
|---|---|---|---|---|
| **Smart Light Query** | `0xEC 0x84` | *(empty)* | `[groupIndex, param1, (optional param2)]`. Live N300: `03 01 01` | **Live-Verified (N300)** |
| **Smart Light Set** | `0xEC 0x85` | `[groupIndex, param1, (optional param2)]` | Echoes updated `[groupIndex, param1, (optional param2)]` | APK-Derived |

| `groupIndex` | Option Class | Payload Layout | Values |
|---|---|---|---|
| `0x01` | `ControlPanelLightOption` | `[0x01, mode]` | `0=WakeUp`, `1=AlwaysOn` |
| `0x02` | `SmartLightSwitchOption` | `[0x02, enabled]` | `0=Off`, `1=On` |
| **`0x03`** | **`MotionSensorLightOption` (N300 Live!)** | **`[0x03, duration, distance]`** | **`duration`** (`MotionSensorLightDuration`): `0=5s`, `1=10s` *(live)*, `2=20s`, `3=AlwaysOn`<br>**`distance`** (`MotionSensorLightDistance`): `0=Far`, `1=Normal` *(live)*, `2=Near` |
| `0x04` | `LightTimerOption` | `[0x04, timer]` | `0=Close`, `1=5min`, `2=10min` |
| `0x05` | `AutoDimmingLightOption` | `[0x05, enabled]` | `0=Off`, `1=On` |
| `0x06` | `AmbientLightSwitchOption` | `[0x06, enabled]` | `0=Off`, `1=On` |

> **IMPORTANT — N300 Group 3 (`0x84`/`0x85`) Hardware & UI Contract (Verified in `CommonSmartLightAc` + `CommandParserHelper.getSmartLight(3)`)**:
> - N300 has **NO brightness percentage (`0..100%`)** and **NO On/Off power switch** for the touch panel light!
> - The ONLY two valid hardware controls are discrete pickers:
>   1. **Wake Duration** (`param1`): `0=5s`, `1=10s`, `2=20s`, `3=Always On`.
>   2. **Sensing Distance** (`param2`): `0=Far` *(APK tip: "您的选择将增加背光的感应距离，受周边环境影响，如出现背光自动亮起的现象，选择‘普通’或‘近距离’可有效改善。")*, `1=Normal`, `2=Near` *(APK tip: "您的选择将缩短背光的感应距离")*.
> - Always send BOTH bytes together: `0x85 [0x03, duration, distance]`. **NEVER** bind `0x85` to a continuous slider or send rapid un-deduplicated writes: every `0x85` frame causes the N300 top touch-panel LED to re-trigger/flash!

*(Other speaker light commands: Legacy LED `0xF7`/`0xF8`, Light Status `0x8F`/`0x90`, Ambient Light RGB `0x6A`/`0x6B`/`0x72`, Ambient Light Timer `0x69`/`0x70` — all silent/unused on N300.)*

### 4.7 Prompt Tone (`0x86` / `0x87`) — **Live-Verified (N300)**

| Command | App / Cmd | TX Payload | RX Payload | Verification |
|---|---|---|---|---|
| **Device Prompt Tone Query** | `0xEC 0x86` | *(empty)* | `[groupId, val1, ...]`. Live N300: **`02 01`** (`PromptToneGI02Option`: `isBluetoothEnabled = true`) | **Live-Verified (N300)** |
| **Device Prompt Tone Set** | `0xEC 0x87` | TLV `[groupId, itemId, val]`. For N300 GI02 (`TipBeepAc.initListener$lambda-0`): **`[0x02, 0x01, 0x01]`** (ON) or **`[0x02, 0x01, 0x00]`** (OFF) | ACK (APK immediately re-queries `0x86` on `0x87` RX to confirm updated state) | APK-Derived (TX exact bytes verified in `TipBeepAc`) |
| **Legacy Prompt Tone / Vol / Built-in** | `0xF9`/`0xFA`, `0x05`/`0x06`, `0x6E`/`0x6F` | 1-byte bool/level (`0..15`) | 1-byte state | **UNSUPPORTED on N300** (`b17` bits 1 & 4 = `0`, silent on live N300) |

### 4.8 Hi-Res / LDAC Audio Codec (`0x91` / `0x92`) — **Live-Verified (N300)**

| Command | App / Cmd | TX Payload | RX Payload | Verification |
|---|---|---|---|---|
| **HD Audio Codec Query** | `0xEC 0x91` | *(empty)* | `[groupIndex, stateIndex]`. Live N300: **`0F 02`** (Group 15 = LDAC only, no LHDC: `0=Off`, `1=44.1/48kHz`, **`2=96kHz`**) | **Live-Verified (N300)** |
| **HD Audio Codec Set** | `0xEC 0x92` | **`[0x0F, 0x00|0x01|0x02]`** (2-byte payload verified in `HDAudioCodecAc.getDataAndSend`) | Updated state *(Warning: speaker reboots/reconnects BT after changing LDAC — require user confirmation!)* | APK-Derived (TX exact bytes verified in `HDAudioCodecAc`) |

### 4.9 Power, Sleep Timer, Standby, Volume Memory & Audio Channel

| Command | App / Cmd | TX Payload | RX Payload | Verification |
|---|---|---|---|---|
| **Auto Power-Off Timer Query** | `0xEC 0xD3` | *(empty)* | 2-byte BE unsigned `minutes` (`0x0000` = disabled) | **Live-Verified (N300: `00 00`)** |
| **Auto Power-Off Timer Set** | `0xEC 0xD1` | 2-byte BE unsigned `minutes` | `[status]` (`0x01` = ok) | APK-Derived |
| **Auto Power-Off Timer Cancel** | `0xEC 0xD2` | *(empty)* | `[status]` (`0x01` = ok) | APK-Derived |
| **No-Audio Auto Power-Off** | `0xEC 0xD7` / `0xD6` | `[0x00/0x01]` | `[0x00/0x01]` | APK-Derived (N300 silent) |
| **Energy Saving Mode** | `0xEC 0xB1` / `0xB2` | `[0x00/0x01]` | `[0x00/0x01]` | **Live-Verified (N300: `00`)** |
| **Power Saving Mode (New)** | `0xED 0x06` / `0x07` | `[0x00, state]` | `[0x00, state]` | APK-Derived (N300 silent) |
| **Power-On Volume Memory** | `0xEC 0x1B` / `0x1C` | `[groupIndex, mode]` (`0=Range, 1=Same`) | `[groupIndex, mode]` | **Live-Verified (N300: `00 00`)** |
| **Audio Channel Config** | `0xEC 0xBB` / `0xBC` | `[groupIndex, channelIndex]` | `[groupIndex, channelIndex]` (Group 1: `1=Mixed`, `2=FrontL/BackR`, `3=FrontR/BackL`; Group 4: `1=RightMain/LeftSub`, `2=LeftMain/RightSub`) | **Live-Verified (N300: `01 01`)** |
| **Bass Volume (Other Speakers)** | `0xEC 0xBE` / `0xBF` | `[gainDb + 6]` (`-6..+6 dB` -> `0..12`) | `[groupIdx, gainDb + 6]` | APK-Derived (N300 silent) |
| **Sub-Out Ratio (Other Speakers)** | `0xED 0x13` / `0x14` | `[0x00, ratioIdx]` (`0=1:1, 1=1:2, 2=1:3`) | `[0x00, ratioIdx]` | APK-Derived (N300 silent) |
| **Equal Loudness (Other Speakers)** | `0xED 0x18` / `0x19` | `[0x00, 0x00/0x01]` | `[0x00, 0x00/0x01]` | APK-Derived (N300 silent) |

### 4.10 Bluetooth Connection & Pairing Management

| Command | App / Cmd | TX Payload | RX Payload | Verification |
|---|---|---|---|---|
| **Multipoint (1-to-2) Query/Set** | `0xEC 0x7C` / `0x7D` | `[groupIdx, enabled]` or legacy `[1/2]` | `[groupIdx, enabled]` (Live N300: `00 00`) | **Live-Verified (N300)** |
| **Disconnect A2DP** | `0xEC 0xCD` | *(empty)* | `[status]` | APK-Derived (Untested for safety) |
| **Enter Pairing Mode (Re-pair)** | `0xEC 0xCF` | *(empty)* | `[status]` | APK-Derived (Untested for safety) |
| **Pairing Record List** | `0xEC 0xAD` | *(empty)* | `[maxCount, connectedCount, ...(len, utf8Name, 6B mac)...]` | APK-Derived (N300 silent) |
| **Connect / Disconnect / Delete Paired MAC** | `0xEC 0xAE` / `0xAF` / `0xB0` | 6-byte raw MAC | `[status]` | APK-Derived (Untested for safety) |

### 4.11 DANGEROUS / DESTRUCTIVE COMMANDS (Require Explicit User Confirmation Dialog!)

| Command | App / Cmd | Effect | Safety Rule |
|---|---|---|---|
| **Factory Reset** | `0xEC 0x07` | Wipes all user EQ, volume, settings & pairings | **NEVER call automatically**; gate behind double confirmation. |
| **Power Off** | `0xEC 0xCE` | Shuts down speaker & drops BLE link | Require explicit user confirmation. |
| **Clear Pairing Records** | `0xEC 0xC7` | Erases all paired Bluetooth hosts | Require explicit user confirmation. |
| **Firmware OTA** | `0xEC 0x10`, `0x11`, `0x12`, `0x13`, `0xE5` | Enters bootloader / flashes firmware | **Out of scope — DO NOT implement or send.** |

### 4.12 Audio Decoding Status (`0x68`) & Hi-Res Gold / Gray Badge State Machine

Documented from `CommandManager.queryAudioDecoding`, `PayloadHandler.handlePayload`, `AudioLogoView` (`updateLogoSupport`, `updateAudioLogoShow`, `updateAudioLogoByC68Command`, `getAudioLogo`, `queryAudioDecoding`), `SpeakerHomeFragment`, and **live hardware-verified on N300-26版 (`AA:BB:CC:DD:EE:01`)**.

| Command | App / Cmd | TX Frame / Payload | RX Frame / Payload | Verification |
|---|---|---|---|---|
| **Audio Decoding Query** | `0xEC 0x68` | Empty payload: **`AA EC 68 00 00 FE`** | 1-byte unsigned status `[code]`: **`BB EC 68 00 01 <code> <crc8>`** (same frame format for both query reply and unsolicited device push!). **Live N300 (USB mode `0F 02`)**: **`BB EC 68 00 01 05 15`** (`code = 0x05` -> Wired Hi-Res **GOLD ACTIVE**!) | **Live-Verified (N300: `0x05`)** |

#### Complete `0x68` Status Code Table (`AudioLogoView.updateAudioLogoByC68Command`)

On every received `0x68` frame (`payload[0] & 0xFF`), Edifier Connect resets all badges to **OFF (Gray)** first, then activates (**GOLD / ON**) the matching badge(s):

| `0x68` Byte | Dec | Active Badge(s) Turned **GOLD / ON** | Meaning / Trigger Scenario |
|---|---|---|---|
| **`0x00`** | `0` | **None — ALL badges GRAY (OFF)** | Standard / non-Hi-Res stream (e.g. BT SBC/AAC, idle, or USB < Hi-Res) |
| `0x01` | `1` | `RES_QCM` | Qualcomm Snapdragon Sound active |
| **`0x04`** | `4` | **`RES_HI` (Hi-Res AUDIO WIRELESS)** | **Bluetooth Wireless Hi-Res active (LDAC / LHDC streaming!)** |
| **`0x05`** | `5` | **`RES_HI_LINE` (Hi-Res AUDIO Wired)** | **Wired Hi-Res active (USB / AUX / Optical / Coax) — LIVE-VERIFIED on N300 USB!** |
| `0x06` | `6` | `RES_192K` | 192 kHz Ultra-Res active |
| `0x09` | `9` | `RES_HI` + `RES_192K` | Wireless Hi-Res + 192 kHz |
| `0x0A` | `10` | `RES_QCM` + `RES_HI` | Snapdragon Sound + Wireless Hi-Res |
| `0x0B` | `11` | `RES_HWA` | HWA / LHDC-HWA active |
| `0x0C` | `12` | `RES_HWA` + `RES_HI` | HWA + Wireless Hi-Res |
| **`0x0D`** | `13` | **`RES_HI` + `RES_HI_LINE`** | Both Wireless & Wired Hi-Res active |
| `0x0E` | `14` | `RES_HWA` + `RES_HI` + `RES_192K` | HWA + Wireless Hi-Res + 192 kHz |
| *Other* | — | **None — ALL badges GRAY (OFF)** | Fallback / unknown codec |

> **Convenience predicates for `RES_HI` / `RES_HI_LINE`**:
> - **`isWirelessHiResActive(code)`** = `code in {0x04, 0x09, 0x0A, 0x0C, 0x0D, 0x0E}`
> - **`isWiredHiResActive(code)`** = `code in {0x05, 0x0D}`

#### Exact Visibility & Gold-vs-Gray Rules (`AudioLogoView`)

1. **Which badge(s) to display in the top-left header (`updateLogoSupport` + `updateAudioLogoShow`)**:
   - Capability gates from `0xD8`:
     - `d8SupportHiRes = (b[20] & 0x04) != 0` (**`true` on N300**, where `b[20] = 0x04`)
     - `d8SupportLineHiRes = (b[23] & 0x10) != 0` (**`false` on N300**, where `b[23] = 0x00`)
   - Active input source flags from `CommandParserHelper.getInputSource(groupIndex)`:
     - For **N300 Group 15 (`0x0F`)**:
       - `0x01` **Bluetooth**: `isHiRes = true`, `isLineHiRes = false`
       - `0x02` **USB-C Audio**: `isHiRes = true`, `isLineHiRes = true`
       - `0x03` **AUX**: `isHiRes = true`, `isLineHiRes = true`
   - Visibility flags (assuming active source `type != 11`):
     - `isShowHiRes = d8SupportHiRes`
     - `isShowLineHiRes = (activeSource.isHiRes && activeSource.isLineHiRes) || d8SupportLineHiRes`
   - Rendered badge selection:
     - **Disconnected**: hide all Hi-Res badges.
     - **If `d8SupportHiRes && d8SupportLineHiRes`** (static dual-badge models, NOT N300): show **both** `RES_HI` and `RES_HI_LINE` side-by-side.
     - **Otherwise (including N300-26版 / M60)**:
       - When `isShowLineHiRes == true` (**USB** or **AUX**): show **ONLY `RES_HI_LINE`** (*Hi-Res AUDIO* square badge).
       - When `isShowHiRes == true && !isShowLineHiRes` (**Bluetooth**): show **ONLY `RES_HI`** (*Hi-Res AUDIO WIRELESS* badge).

2. **When a visible badge turns GOLD (Active) vs stays GRAY (Inactive)**:
   - Newly shown badges initialize in **GRAY (Inactive)** state.
   - **Speakers with `inputSourceGroup >= 15` (including N300 Group `0x0F`)**:
     - Do **NOT** unconditionally light up Gold based on input source! Always query **`0x68`** (`AA EC 68 00 00 FE`) and apply the `0x68` code table above:
       - **USB / AUX** (`RES_HI_LINE` shown): **GOLD** if `0x68` returns `0x05` (or `0x0D`), **GRAY** if `0x00` (or any other value). *(Verified on desk N300 in USB mode: `0x68 -> 0x05` -> **GOLD**!)*
       - **Bluetooth** (`RES_HI` shown): **GOLD** if `0x68` returns `0x04` (LDAC active! or `0x09`/`0x0A`/`0x0C`/`0x0D`/`0x0E`), **GRAY** if `0x00` (SBC/AAC or idle).
   - **Legacy speakers with `inputSourceGroup < 15`** (`updateAudioLogoByInputSource`):
     - If `activeSource.isHiRes && activeSource.isLineHiRes`: immediately light `RES_HI_LINE` **GOLD** without needing `0x68`; otherwise query `0x68`.
   - **Query & refresh triggers (matching Edifier Connect)**:
     1. **On initial connect / startup sync** (after `0xD8` and `0x61`; Edifier Connect retries `0x68` up to 5× at 1s intervals until the first `0x68` response arrives).
     2. **Immediately after every Input Source switch (`0x62` ACK or unsolicited `0x61` push)** — and reset cached `lastAppliedAudioDecoding` so the new badge (`RES_HI` <-> `RES_HI_LINE`) always refreshes cleanly!
     3. **On unsolicited `BB EC 68 00 01 <code> <crc8>` notifications** from the speaker (parsed by the exact same `0x68` handler).
     4. **On app window resume / foreground**, after **LDAC setting (`0x92`) changes**, or on **A2DP state (`0xC3`) changes** (helpful on desktop where Bluetooth codec renegotiation may occur outside the app).

3. **Bundled Official Badge Assets (`assets/icons/hires/`)**:
   - Layout in Edifier Connect (`AudioLogoView`): top-left horizontal row, fixed height **`30dp`** (aspect-preserving width), `10dp` spacing between multiple badges. Clicking Hi-Res badges has no modal dialog in Edifier Connect (only `RES_QCM` opens a Snapdragon dialog); desktop UI may show a crisp hover tooltip explaining Gold vs Gray trigger state (e.g., *"Hi-Res Audio 已激活 (USB / 0x05)"* vs *"Hi-Res Audio Wireless 未触发 (请切换至 LDAC 编码)"*).

   | Badge Type (`AudioResType`) | Surface Theme | State | Asset (`assets/icons/hires/`) | Dimensions |
   |---|---|---|---|---|
   | **`RES_HI`** (*Hi-Res AUDIO WIRELESS*) | **Dark** | **GOLD (ON)** | `icon_audio_hi_res_on_white.png` *(white "WIRELESS" text on dark strip)* | `120 × 150` |
   | **`RES_HI`** (*Hi-Res AUDIO WIRELESS*) | **Dark** | **GRAY (OFF)** | `icon_audio_hi_res_off_white.png` *(muted gray + white "WIRELESS" text)* | `120 × 150` |
   | **`RES_HI`** (*Hi-Res AUDIO WIRELESS*) | **Light** | **GOLD (ON)** | `icon_audio_hi_res_on_black.png` *(black "WIRELESS" text, transparent bg)* | `96 × 120` |
   | **`RES_HI`** (*Hi-Res AUDIO WIRELESS*) | **Light** | **GRAY (OFF)** | `icon_audio_hi_res_off_black.png` *(muted gray + gray "WIRELESS" text)* | `96 × 120` |
   | **`RES_HI_LINE`** (*Hi-Res AUDIO Wired*) | **Light & Dark** | **GOLD (ON)** | `icon_audio_hi_res_line_on.png` *(square gold/black JAS Hi-Res Audio)* | `150 × 150` |
   | **`RES_HI_LINE`** (*Hi-Res AUDIO Wired*) | **Light & Dark** | **GRAY (OFF)** | `icon_audio_hi_res_line_off.png` *(square muted/grayed-out JAS Hi-Res Audio)* | `151 × 150` |

---

## 5. Recommended Startup Sync Sequence

After BLE connect -> discover service `4809XXXX-...` -> subscribe CCCD on `48090001-...`:
1. Send **`0xEC 0xD8`** (Device Capabilities) -> parse EQ group (`b[13]`), capability flags (`b[19..29]`).
2. Send **`0xEC 0xC9`** (Name), **`0xEC 0xC6`** (Firmware Version), **`0xEC 0xC8`** (Classic BT MAC).
3. Send **`0xEC 0x66`** (Volume & `maxVolume`), **`0xEC 0x61`** (Input Source group & active source), **`0xEC 0xD5`** (Active EQ preset).
4. If Custom EQ is in the EQ group (e.g. `Customized` in Group 19), send **`0xEC 0x43`** (Custom EQ bands).
5. Based **strictly** on `0xD8` capability bits (do NOT probe or expose unsupported features):
   - `(b[20] & 0x04) != 0` or `(b[23] & 0x10) != 0` or active source `isHiRes` -> send **`0xEC 0x68`** (Audio Decoding / Hi-Res active status; also re-query after every `0x62` input switch and listen for unsolicited `0x68` notifications!)
   - `b[21] & 0x10` -> send **`0xEC 0x84`** (Smart Light / Touch Panel)
   - `b[21] & 0x20` -> send **`0xEC 0x86`** (Prompt Tone)
   - `b[22] & 0x01` -> send **`0xEC 0x91`** (HD Audio Codec / LDAC)
   - Only query `0xD3` if `b[9] > 0`, `0xD7` if `b[8] == 1`, `0xB1` if `b[23] & 0x01`, `0xBB` if `b[23] & 0x80`, `0x1B` if `b[26] & 0x20`, `0x7C` if `b[20] & 0x80` (all `0`/absent on N300-26版).
6. Pace commands sequentially (wait for RX frame or ~350–500 ms timeout) so responses never collide on slow BLE stacks.

---

## 6. Verification Matrix (Live Hardware vs APK-Derived)

| Feature / Command | Status | Evidence |
|---|---|---|
| BLE Adv `0x07E0` + `0x9503`, GATT `48099503` / `48090001` / `48090002`, MTU 200, `WriteWithResponse` | **LIVE-VERIFIED** | Live N300-26版 Windows WinRT GATT session |
| V2 Framing (`AA EC ... crc8` / `BB EC ... crc8`) | **LIVE-VERIFIED** | 17 distinct read commands + 4 write commands passed CRC8 |
| `0xD8` Capability Bitmap (24B, EQ Group 19, Volume, InputSource, Hi-Res, SmartLight, PromptTone, LDAC) | **LIVE-VERIFIED** | Live N300-26版 `0xD8` response (24 bytes) |
| `0xC6` Version (`1.0.0`), `0xC8` MAC (e.g. `AA:BB:CC:DD:EE:02`), `0xC9` Name (`EDIFIER N300`) | **LIVE-VERIFIED** | Live N300-26版 identity read queries |
| `0x66` Volume Query (`max=16, cur=16`) & `0x67` Volume Set (`16 -> 15 -> 16`, **5B short-ACK quirk `BB EC 67 01 0F`**) | **LIVE-VERIFIED** | Live N300-26版 reversible volume step & restore |
| `0x61` Input Source Query (`0F 02` = Group 15 / USB) | **LIVE-VERIFIED** | Live N300-26版 USB mode read |
| **`0x68` Audio Decoding / Hi-Res Status Query (`05` = `RES_HI_LINE` Wired Hi-Res GOLD ACTIVE in USB mode)** | **LIVE-VERIFIED** | **Live N300-26版 USB mode (`BB EC 68 00 01 05 15`)** |
| `0xD5` EQ Query & `0xC4` EQ Set (`0 Music -> 1 Monitor -> 0 Music`) | **LIVE-VERIFIED** | Live N300-26版 reversible EQ switch & restore |
| `0x43` Custom EQ Query (`Group 2`, 6 fixed bands 62..16k Hz, `-3..+3 dB` step `0.5 dB`) | **LIVE-VERIFIED** | Live N300-26版 26-byte Custom EQ response |
| `0x84` Smart Light (`03 01 01` = MotionSensor 10s / Normal) | **LIVE-VERIFIED** | Live N300-26版 Group 3 Motion Light read |
| `0x86` Prompt Tone (`02 01` = GI02 Enabled), `0x91` LDAC (`0F 02` = 96 kHz), `0xC3` A2DP State (`03`) | **LIVE-VERIFIED** | Live N300-26版 settings & A2DP state reads |
| `0xD3` (`00 00`), `0xB1` (`00`), `0x1B` (`00 00`), `0x7C` (`00 00`), `0xBB` (`01 01`) | **FIRMWARE STUB (UNSUPPORTED IN `0xD8`)** | `0xD8` sets all 5 to `0`/absent -> **HIDDEN by Edifier Connect `CommandParserHelper.getSpeakerSettings`** |
| `0x62` Input Set, `0x44`–`0x47` Custom EQ Write, `0x85` Smart Light Set, `0x87` Prompt Tone Set, `0x92` LDAC Set, `0xCA` Name Set, V1 framing, XOR `0xA5` encryption | **APK-DERIVED** | Analyzed `CommandManager` + `CommonSmartLightAc` + `TipBeepAc` + `HDAudioCodecAc` |
| Destructive commands (`0x07`, `0xCE`, `0xC7`, `0xCD`, `0xCF`, OTA) | **APK-DERIVED (NEVER SENT)** | Intentionally excluded from live probe for hardware safety |

---

## 7. Authoritative N300-26版 (`id=607`, fw `1.0.0`) Feature Support Audit Matrix

Derived from live 24-byte `0xD8` (`00 00 01 05 01 01 01 00 00 00 01 01 0A 13 01 00 00 20 00 03 04 30 01 00`) cross-checked line-by-line against Edifier Connect v8.5.5 `CommandParserHelper.getSpeakerSettings`, `AudioLogoView`, `PatchManager.patchRepair`, `CommonSmartLightAc`, `TipBeepAc`, and `HDAudioCodecAc`:

### 7.1 Genuinely Supported Features (KEEP)

| Feature | `0xD8` Gate | Query / Set Commands | Exact Payload & UI Control |
|---|---|---|---|
| **Hi-Res Gold / Gray Status Badge** | `b[20] & 0x04 = 1` (`b[23] & 0x10 = 0`) | `0x68` (read & unsolicited push) | Top-left badge: **USB/AUX** shows `RES_HI_LINE` (`icon_audio_hi_res_line_{on,off}.png`), **GOLD** when `0x68` in `{0x05, 0x0D}` (live USB=`0x05`!), **GRAY** otherwise; **Bluetooth** shows `RES_HI` (`icon_audio_hi_res_{on,off}_{white,black}.png`), **GOLD** when `0x68` in `{0x04, 0x09, 0x0A, 0x0C, 0x0D, 0x0E}` (LDAC active), **GRAY** when `0x00` (SBC/AAC/idle). Re-query `0x68` on connect & input source switch. |
| **Volume & Software Mute** | `b[19] & 0x02 = 1` | `0x66` / `0x67` | Query RX `[max=16, cur]`; Set TX `[0..16]`; **5B short-ACK quirk `BB EC 67 01 0F`**; mute via `0` + cached restore |
| **Input Source** | `b[19] & 0x01 = 1` | `0x61` / `0x62` | Group `0x0F`: `1=BT`, `2=USB`, `3=AUX`; Set TX `[0x0F, val]` |
| **EQ Presets** | `b[13] = 0x13 (19)` | `0xD5` / `0xC4` | Group 19: `0=Music`, `1=Monitor`, `2=Game`, `3=Movie`, `4=DIY`; Set TX `[idx]` |
| **Custom 6-Band Graphic EQ** | `b[13] = 19` (has DIY) | `0x43` / `0x44` / `0x45` | Group `0x02`: 6 fixed freqs (`62/250/1k/4k/8k/16k Hz`), `-3.0..+3.0 dB` step `0.5 dB` (`rawGain 0..12`, `0x06=0dB`), 4B/band `[bandIdx, freqHi, freqLo, rawGain]` (no Q, no freq edit) |
| **Touch Panel Motion Light** | `b[21] & 0x10 = 1` | `0x84` / `0x85` | Group `0x03` (`MotionSensorLightOption`): **2 discrete pickers ONLY** — **Duration** `0=5s, 1=10s, 2=20s, 3=AlwaysOn` + **Distance** `0=Far, 1=Normal, 2=Near`. TX `[0x03, dur, dist]`. **NO brightness slider, NO On/Off switch!** |
| **Device Prompt Tone** | `b[21] & 0x20 = 1` | `0x86` / `0x87` | GI02 (`PromptToneGI02Option`): Query RX `[0x02, 0/1]`; Set TX `[0x02, 0x01, 0/1]` (re-query `0x86` after `0x87` ACK) |
| **HD Audio Codec (LDAC)** | `b[22] & 0x01 = 1` | `0x91` / `0x92` | Group `0x0F` (LDAC only, no LHDC): `0=Off`, `1=44.1/48kHz`, `2=96kHz`; Set TX `[0x0F, val]`. **Warn user: speaker reboots/reconnects BT on change!** |
| **Bluetooth Name Read/Edit** | `b[2]=1, b[3]=5` | `0xC9` / `0xCA` | UTF-8, max **30 bytes** (`b[3]=5`); rename takes effect after reboot |
| **Firmware Version & MAC** | `b[5]=1` | `0xC6`, `0xC8` | Read-only metadata (e.g. `1.0.0`, `AA:BB:CC:DD:EE:02`) |
| **Disconnect Bluetooth Audio** | `b[6] = 1` | `0xCD` | Empty payload; confirm dialog recommended |
| **Power Off** *(optional)* | `b[10] = 1` | `0xCE` | Destructive (drops BLE link); confirm dialog if exposed |
| **Factory Reset** | `b[17] & 0x20 = 1` | `0x07` | Destructive; double-confirm dialog ONLY |

### 7.2 Unsupported / Stub Features on N300-26版 (REMOVE / HIDE)

| Feature | Why Unsupported on N300-26版 | Action |
|---|---|---|
| **Touch Light Brightness (`0..100%`)** | Group 3 (`MotionSensorLightOption`) has **NO brightness parameter**; mapping a continuous slider to `distance` flooded `0x85` and flashed the speaker LED! | **DELETE slider**, replace with discrete Duration + Distance selectors |
| **Touch Light On/Off Switch** | Group 3 has **NO Off enum** (`0=5s` is the minimum wake time, not Off!) | **DELETE toggle** |
| **Prompt Tone Volume (`0x05`/`0x06`)** | `b[17] & 0x10 = 0` *(note: bit 4 `0x10`, NOT bit 2 `0x04`!)*; silent on live N300 | **DELETE / HIDE** |
| **Enter Bluetooth Pairing (`0xCF`)** | `b[7] = 0` AND `PatchManager.patchRepair` does NOT include `9503`/`7e00` | **HIDE** on N300 (separate from `b[6]` Disconnect A2DP `0xCD`!) |
| **No-Audio Auto Power-Off (`0xD7`/`0xD6`)** | `b[8] = 0`; silent on live N300 | **HIDE** |
| **Timed Sleep Timer (`0xD3`/`0xD1`/`0xD2`)** | `b[9] = 0`; HIDDEN by Edifier Connect (`0xD3 -> 00 00` is a firmware stub) | **HIDE** (gate strictly on `b[9] > 0`) |
| **Smart Standby / Energy Saving (`0xB1`/`0xB2`)** | `b[23] & 0x01 = 0`; HIDDEN by Edifier Connect (`0xB1 -> 00` is a firmware stub) | **HIDE** (gate strictly on `b[23] & 0x01`) |
| **Audio Channel Config (`0xBB`/`0xBC`)** | `b[23] & 0x80 = 0`; HIDDEN by Edifier Connect (`0xBB -> 01 01` is a firmware stub) | **HIDE** (gate strictly on `b[23] & 0x80`) |
| **Power-On Volume Memory (`0x1B`/`0x1C`)** | `b[26]` absent on 24B `0xD8`; HIDDEN by Edifier Connect (`0x1B -> 00 00` is a stub) | **HIDE** |
| **Multipoint 1-to-2 (`0x7C`/`0x7D`)** | `b[20] & 0x80 = 0`; HIDDEN by Edifier Connect (`0x7C -> 00 00` is a stub) | **HIDE** |
| **Legacy LED (`0xF7`/`0xF8`) / Legacy Beep (`0xF9`/`0xFA`)** | `b[17] & 0x01 = 0`, `b[17] & 0x02 = 0` | **HIDE** |
| **Multi-color Product Swatches** | `products_release.json` `id=607`/`363` has **only ONE** `ProductImageLink` and `otherImages: []` | **HIDE** color swatch picker when all variants share 1 image URL |
