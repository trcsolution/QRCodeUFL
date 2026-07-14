# Crystal Reports COM/.NET UFL — research notes

Why this document exists: getting a custom COM User Function Library to appear under
**Functions → Additional Functions** in the Crystal Reports designer is poorly documented, and
most of what circulates online is wrong or applies only to *native* C UFLs. These are the
verified findings behind this project's implementation.

## The original problem

A COM UFL (`u2lQRCodeUFL.dll`, class `CULQRCode`) activated correctly over COM — verified with
`New-Object -ComObject` — yet **never appeared** in the Formula Editor's Additional Functions
list in the Visual Studio–embedded Crystal designer, across many attempts:

- native-style `u2l*` / `CUL*` naming
- `AutoDual`, then an explicit IDispatch-only interface
- `RegAsm /codebase`, 32-bit and 64-bit, with and without a `.tlb`
- deploying next to `u2lcom.dll` in both Crystal installs, and into `SysWOW64`
- a self-describing introspection contract (`NumberOfFunctions`, `FunctionName`,
  `NumberOfArguments`, `ArgumentType`, `FunctionType`, `Execute`)

All of it activated fine over COM. None of it was ever listed by the designer.

## Finding 1 — the VS-embedded designer *does* support COM UFLs

**SAP KBA 1369950** lists in its Environment section *"SAP Crystal Reports, developer for Visual
Studio — all versions"*, and documents that the functions do **not** appear under a node named
`u2lcom.dll` (as the older SDK docs claim). They appear under a node named:

> **COM and .NET UFLs**

So there was never a need to fall back to a native `byte[]` image-blob approach.

Source: <https://userapps.support.sap.com/sap/support/knowledge/en/1369950>

## Finding 2 — there is no introspection contract

The `NumberOfFunctions` / `FunctionName` / `Execute(...)` shape was the central wrong assumption.
It appears in **no** SAP documentation and in no working sample. What SAP's own blog, Brian
Bischof's tutorial, and the commercial ConnectCode QR UFL (`CRUFL_QRCodeBarcode.dll`) all do
instead:

1. **Each public method of the COM default interface *is* a formula function.** `u2lcom.dll`
   enumerates them from type information. Nothing self-describing is involved.
2. The interface must be **dual** — `[InterfaceType(ComInterfaceType.InterfaceIsDual)]` — and the
   class `[ClassInterface(ClassInterfaceType.None)]`. An IDispatch-only dispinterface is not
   enumerable.
3. Parameters and return values must use types Crystal can map: `string`, `double`, `bool`,
   `DateTime`. Notably `Execute(string, object[])` marshals as `SAFEARRAY(VARIANT)`, which Crystal
   cannot map — so the old introspection interface could never have been listed even in principle.

## Finding 3 — discovery is by ProgID prefix, not by file name

The class's **ProgID must start with `CRUFL`** (here `CRUFL_QRCodeUFL.QRFunctions`). This was
already correct in the original attempts.

The `u2l*.dll` file-name convention and the `CUL*` class-name convention apply **only to native C
UFLs**, not to COM UFLs. Renaming the assembly to `u2lQRCodeUFL.dll` accomplished nothing.

## Finding 4 — GAC installation is mandatory (this was the actual blocker)

**SAP KBA 1266912**, "How to deploy Crystal Reports UFL created in Visual Studio .NET", gives
exactly our symptom (custom functions absent from the designer) and resolves it with: install the
assembly **into the GAC**, *then* register it with **RegAsm**.

Every earlier attempt used `RegAsm /codebase` *without* the GAC — and could not have done
otherwise, because the assembly was never strong-named. Copying the DLL next to `u2lcom.dll` is
neither required nor sufficient.

Source: <https://userapps.support.sap.com/sap/support/knowledge/en/1266912>

## Finding 5 — bitness

Visual Studio 2022's `devenv.exe` is 64-bit, so the **64-bit registry view** is the one its
embedded designer reads. Standalone `crw32.exe`-style hosts read the 32-bit view. An AnyCPU,
strong-named assembly in `GAC_MSIL` serves both; the COM registration must be written to **both
registry views**. The installer in this repo does exactly that.

For the record: the `CRUFL_SAP_B1` UFL found on the original machine was registered *only* in the
32-bit (`WOW6432Node`) view with `/codebase` and was **not** in the GAC — it targets SAP Business
One's 32-bit client, and was never evidence of a pattern that would work for a 64-bit VS 2022
designer.

## Finding 6 — `RegisterForComInterop` will silently break the installed UFL

With `<RegisterForComInterop>true</RegisterForComInterop>` in the csproj, **every local build
re-runs RegAsm** and overwrites the machine-wide COM registration with one whose `CodeBase` points
into `bin\Debug`. This was observed live: a Visual Studio rebuild replaced a correct GAC-backed
registration with a stale unsigned one, re-breaking the designer.

The property is therefore set to `false`. The MSI owns registration.

## Sources

- [SAP KBA 1369950 — U2lcom.dll is not appearing under Additional Functions](https://userapps.support.sap.com/sap/support/knowledge/en/1369950)
- [SAP KBA 1266912 — How to deploy Crystal Reports UFL created in Visual Studio .NET](https://userapps.support.sap.com/sap/support/knowledge/en/1266912)
- [SAP blog — Creating Crystal Reports User Function Libraries (UFL) with Visual Studio .NET](https://blogs.sap.com/2009/05/22/creating-crystal-reports-user-function-libraries-ufl-with-visual-studio-net/)
- [Brian Bischof — 7.09 .NET User Function Libraries](http://www.crystalreportsonlinetraining.com/training/7-9-net-user-function-libraries-ufls/)
- [ConnectCode — Crystal Reports QR Code UFL](https://www.barcoderesource.com/CrystalReports_QRCode_UFL.shtml)
