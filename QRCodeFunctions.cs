using System;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using QRCoder;

namespace QRCodeUFL
{
    /// <summary>
    /// Crystal Reports COM/.NET User Function Library (UFL).
    ///
    /// Contract verified against SAP's documentation (KBA 1266912, KBA 1369950,
    /// SAP blog "Creating Crystal reports User Function Libraries (UFL) with
    /// Visual Studio .NET"):
    ///   - There is NO introspection contract (NumberOfFunctions/Execute/...).
    ///     u2lcom.dll enumerates the methods of the COM default interface via
    ///     type info; every method becomes a formula function directly.
    ///   - The interface must be a DUAL interface (InterfaceIsDual), the class
    ///     ClassInterfaceType.None.
    ///   - Discovery is by ProgID prefix "CRUFL".
    ///   - Method signatures may only use types Crystal can map: string,
    ///     double, bool, DateTime. No arrays/objects/out params.
    ///   - The assembly must be strong-named, installed into the GAC, and
    ///     registered with regasm (see register-ufl.ps1).
    ///
    /// The "u2l*.dll" / "CUL*" naming convention applies to NATIVE C UFLs
    /// only, not to COM UFLs.
    ///
    /// Functions appear in the Formula Workshop under
    /// Functions > Additional Functions > COM and .NET UFLs (u2lcom.dll).
    /// </summary>
    [Guid("F4A9C1D2-3E5B-4A6C-9D8E-1B2C3D4E5F61")]
    [InterfaceType(ComInterfaceType.InterfaceIsDual)]
    [ComVisible(true)]
    public interface IQRFunctions
    {
        [DispId(1)]
        string QRCodeFromPrice(double value);

        [DispId(2)]
        string QRCodeFromText(string text);
    }

    [Guid("F4A9C1D2-3E5B-4A6C-9D8E-1B2C3D4E5F60")]
    [ClassInterface(ClassInterfaceType.None)]
    [ComDefaultInterface(typeof(IQRFunctions))]
    [ComVisible(true)]
    [ProgId("CRUFL_QRCodeUFL.QRFunctions")]
    public class QRFunctions : IQRFunctions
    {
        static QRFunctions()
        {
            // When the assembly is loaded from the GAC (the documented UFL
            // deployment), QRCoder.dll resolves from the GAC as well — it is
            // strong-named and installed by register-ufl.ps1. This handler is
            // a fallback for /codebase-style registration, where the host
            // process (devenv.exe, crw32.exe) would otherwise probe its own
            // directory instead of the UFL's folder.
            AppDomain.CurrentDomain.AssemblyResolve += ResolveFromUflFolder;
        }

        private static Assembly ResolveFromUflFolder(object sender, ResolveEventArgs args)
        {
            try
            {
                string uflFolder = Path.GetDirectoryName(
                    new Uri(Assembly.GetExecutingAssembly().CodeBase).LocalPath);

                string simpleName = new AssemblyName(args.Name).Name;
                string candidate = Path.Combine(uflFolder, simpleName + ".dll");

                if (File.Exists(candidate))
                {
                    return Assembly.LoadFrom(candidate);
                }
            }
            catch
            {
                // Fall through and let the default resolution fail normally.
            }

            return null;
        }

        /// <summary>
        /// Generates a QR code image for the supplied value and returns the
        /// full path to the generated PNG file. Bind this returned path to a
        /// Crystal Reports Picture object's "Graphic Location" conditional
        /// formula so the image is rendered on the fly.
        /// </summary>
        /// <param name="value">The value to encode (e.g. the Price).</param>
        /// <returns>Absolute file path to the generated PNG QR code.</returns>
        public string QRCodeFromPrice(double value)
        {
            // Format consistently so identical prices reuse the same cached file.
            string text = value.ToString("0.00");
            return GenerateQRCodeFile(text);
        }

        /// <summary>
        /// Generates a QR code image for an arbitrary string and returns the
        /// full path to the generated PNG file.
        /// </summary>
        /// <param name="text">The text to encode.</param>
        /// <returns>Absolute file path to the generated PNG QR code.</returns>
        public string QRCodeFromText(string text)
        {
            if (text == null)
            {
                text = string.Empty;
            }

            return GenerateQRCodeFile(text);
        }

        private string GenerateQRCodeFile(string text)
        {
            // Cache generated images in a dedicated temp folder. The file name is
            // a hash of the content so repeated renders of the same value do not
            // regenerate the image and the path stays stable within a report run.
            string folder = Path.Combine(Path.GetTempPath(), "CrystalQRCodes");
            Directory.CreateDirectory(folder);

            string fileName = Hash(text) + ".png";
            string fullPath = Path.Combine(folder, fileName);

            if (!File.Exists(fullPath))
            {
                byte[] pngBytes = CreateQrPng(text);
                File.WriteAllBytes(fullPath, pngBytes);
            }

            return fullPath;
        }

        private byte[] CreateQrPng(string text)
        {
            // QRCoder cannot encode an empty payload; use a single space so the
            // report still renders a (blank) picture instead of throwing.
            if (string.IsNullOrEmpty(text))
            {
                text = " ";
            }

            using (QRCodeGenerator generator = new QRCodeGenerator())
            {
                QRCodeData data = generator.CreateQrCode(text, QRCodeGenerator.ECCLevel.Q);
                PngByteQRCode qr = new PngByteQRCode(data);
                return qr.GetGraphic(10);
            }
        }

        private string Hash(string text)
        {
            using (SHA1 sha1 = SHA1.Create())
            {
                byte[] bytes = sha1.ComputeHash(Encoding.UTF8.GetBytes(text));
                StringBuilder sb = new StringBuilder(bytes.Length * 2);
                foreach (byte b in bytes)
                {
                    sb.Append(b.ToString("x2"));
                }
                return sb.ToString();
            }
        }
    }
}
