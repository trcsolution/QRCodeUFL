# QR Code UFL for Crystal Reports

A **User Function Library (UFL)** that adds QR code generation to the Crystal Reports formula
language. Once installed, you can write this in any Crystal formula:

```
QRCodeFromText ({Customer.CustomerID})
QRCodeFromPrice ({Item.Price})
```

Each function generates a QR code PNG and returns the **full path to the image file**, which you
bind to a Picture object's *Graphic Location* so the code is rendered on the fly.

Works with **SAP Crystal Reports, developer for Visual Studio** (the designer embedded in Visual
Studio) and with the standalone Crystal Reports designer. Both 32-bit and 64-bit hosts are
supported.

---

## Install

1. Download **`QRCodeUFL-1.0.0.msi`** from the
   [latest release](https://github.com/trcsolution/QRCodeUFL/releases/latest).
2. Run it (it will prompt for administrator rights — it must install into the GAC and register a
   COM class machine-wide).
3. **Restart Visual Studio** (or the Crystal designer) if it was open. The designer only scans for
   UFLs at startup.

To remove it: *Settings → Apps → QR Code UFL for Crystal Reports → Uninstall*, or
`msiexec /x QRCodeUFL-1.0.0.msi`.

## Usage

In the Crystal Reports **Formula Workshop**, the functions appear under:

> **Functions → Additional Functions → COM and .NET UFLs**

### Putting a QR code on a report

1. Insert any picture onto the report (*Insert → Picture*) — the image itself doesn't matter, it's
   just a placeholder that will be replaced at render time.
2. Right-click the picture → **Format Graphic → Picture** tab.
3. Next to **Graphic Location**, click the formula (**X-2**) button.
4. Enter a formula that returns a path, for example:

   ```
   QRCodeFromText ({Customer.CustomerID})
   ```

5. Save and refresh the report. Each row renders its own QR code.

### Functions

| Function | Argument | Returns |
| --- | --- | --- |
| `QRCodeFromText (text)` | `String` — any text to encode | `String` — full path to the generated PNG |
| `QRCodeFromPrice (value)` | `Number` — encoded as `0.00` | `String` — full path to the generated PNG |

Generated images are cached in `%TEMP%\CrystalQRCodes\`, named by a hash of their content, so the
same value is only ever rendered once.

---

## How it works (and why the usual advice doesn't)

Getting a COM UFL to actually *appear* in the Formula Editor is the hard part, and most guidance
online is wrong because it describes **native C UFLs**, not COM ones. The rules that actually
matter:

- **Each public method of the COM default interface is a formula function.** There is no
  self-describing "introspection" contract (`NumberOfFunctions` / `Execute` / …) — that shape
  appears in no SAP documentation and is never enumerated.
- The COM interface must be **dual** (`InterfaceIsDual`); the class must be
  `ClassInterfaceType.None`. An IDispatch-only dispinterface is invisible to Crystal.
- Only types Crystal can map may appear in signatures: `String`, `Number`/`double`, `Boolean`,
  `DateTime`.
- The **ProgID must start with `CRUFL`** (here: `CRUFL_QRCodeUFL.QRFunctions`). The `u2l*` file
  name and `CUL*` class name conventions apply only to native UFLs and do nothing here.
- The assembly must be **strong-named and installed into the GAC**, then COM-registered
  ([SAP KBA 1266912](https://userapps.support.sap.com/sap/support/knowledge/en/1266912)).
  `RegAsm /codebase` alone is not enough — this is the single most common reason a UFL never shows
  up.
- Because VS 2022's `devenv.exe` is 64-bit, the registration must exist in the **64-bit registry
  view**; 32-bit hosts need the 32-bit view. The MSI writes both.

Full write-up with sources: [docs/COM-UFL-Research.md](docs/COM-UFL-Research.md).

## Building from source

```powershell
dotnet tool install --global wix --version 5.0.2   # once
.\build.ps1                                        # -> dist\QRCodeUFL-1.0.0.msi
```

(WiX 6 and later require accepting the paid Open Source Maintenance Fee EULA; v5 is the last
freely licensed line, so the build pins to it.)

Requires Visual Studio 2022 (or the Build Tools) and the .NET Framework 4.6.1 targeting pack.

> **Note on `RegisterForComInterop`:** it is deliberately set to `false` in the project file. With
> it enabled, every local build re-runs RegAsm and overwrites the machine-wide registration with
> one pointing into `bin\Debug`, which silently breaks the installed UFL. The MSI owns
> registration. For a quick dev loop against a local build, use
> [`tools/register-dev.ps1`](tools/register-dev.ps1) (elevated) instead.

The `QRCodeUFL.snk` key is committed intentionally: the GAC requires a strong name, and the
installer's COM registration hardcodes the resulting `PublicKeyToken`. A strong name is an identity,
not a security signature.

## License

MIT — see [LICENSE](LICENSE).
