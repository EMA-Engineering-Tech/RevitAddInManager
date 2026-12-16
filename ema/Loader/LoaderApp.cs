using System;
using System.IO;
using System.Reflection;
using Autodesk.Revit.UI;

namespace EMA.RevitAddinManagerLoader
{
    /// <summary>
    /// Entry point named in RevitAddinManager.addin. It looks at which Revit
    /// version is running and loads the matching RevitAddinManager build from
    /// the subfolder with that year's name, e.g. RevitAddinManager\2025\.
    ///
    /// Supporting a new Revit year needs no change here: add a build in a new
    /// year folder. If the folder is missing, the user gets one clear message
    /// and Revit carries on normally.
    /// </summary>
    public class LoaderApp : IExternalApplication
    {
        private const string TargetAssemblyFile = "RevitAddinManager.dll";
        private const string TargetTypeName = "RevitAddinManager.App";
        private const string DialogTitle = "Add-In Manager";

        private static string _versionFolder;
        private IExternalApplication _inner;

        public Result OnStartup(UIControlledApplication application)
        {
            string revitVersion = application.ControlledApplication.VersionNumber;
            string loaderFolder = Path.GetDirectoryName(typeof(LoaderApp).Assembly.Location) ?? string.Empty;
            _versionFolder = Path.Combine(loaderFolder, revitVersion);
            string targetPath = Path.Combine(_versionFolder, TargetAssemblyFile);

            if (!File.Exists(targetPath))
            {
                Log($"Revit {revitVersion}: no build found at {targetPath}. Add-In Manager not loaded.");
                TaskDialog.Show(DialogTitle,
                    $"Add-In Manager is not available for Revit {revitVersion} yet, so it was not loaded.\n\n" +
                    "Revit will work normally. Please let the BIM team know.\n\n" +
                    $"Missing: {targetPath}");
                // Succeeded, so Revit does not show a second error dialog.
                return Result.Succeeded;
            }

            AppDomain.CurrentDomain.AssemblyResolve += ResolveFromVersionFolder;
            try
            {
                Assembly assembly = Assembly.LoadFrom(targetPath);
                Type appType = assembly.GetType(TargetTypeName, throwOnError: true);
                _inner = (IExternalApplication)Activator.CreateInstance(appType);
                Result result = _inner.OnStartup(application);
                Log($"Revit {revitVersion}: loaded {targetPath} ({result}).");
                return result;
            }
            catch (Exception ex)
            {
                Exception root = ex is TargetInvocationException && ex.InnerException != null ? ex.InnerException : ex;
                Log($"Revit {revitVersion}: failed to load {targetPath}: {root}");
                TaskDialog.Show(DialogTitle,
                    $"Add-In Manager could not be loaded in Revit {revitVersion}.\n\n" +
                    "Revit will work normally. Please let the BIM team know.\n\n" +
                    $"{root.GetType().Name}: {root.Message}");
                return Result.Failed;
            }
        }

        public Result OnShutdown(UIControlledApplication application)
        {
            try
            {
                return _inner?.OnShutdown(application) ?? Result.Succeeded;
            }
            catch (Exception ex)
            {
                Log($"OnShutdown failed: {ex}");
                return Result.Failed;
            }
        }

        /// <summary>
        /// Resolves the add-in's own dependencies (RevitElementBipChecker,
        /// Newtonsoft.Json, ...) from the matching year folder only.
        /// </summary>
        private static Assembly ResolveFromVersionFolder(object sender, ResolveEventArgs args)
        {
            if (string.IsNullOrEmpty(_versionFolder)) return null;

            string name = new AssemblyName(args.Name).Name;
            string candidate = Path.Combine(_versionFolder, name + ".dll");
            if (!File.Exists(candidate)) return null;

            // Hand back the copy already loaded from this folder, if any, so the
            // same file is never loaded twice (WPF looks assemblies up by name).
            foreach (Assembly loaded in AppDomain.CurrentDomain.GetAssemblies())
            {
                if (loaded.IsDynamic) continue;
                string location;
                try { location = loaded.Location; } catch { continue; }
                if (string.Equals(location, candidate, StringComparison.OrdinalIgnoreCase)) return loaded;
            }

            try { return Assembly.LoadFrom(candidate); }
            catch (Exception ex)
            {
                Log($"Could not load dependency {candidate}: {ex.Message}");
                return null;
            }
        }

        private static void Log(string message)
        {
            try
            {
                string folder = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "EMA", "RevitAddinManager");
                Directory.CreateDirectory(folder);
                File.AppendAllText(Path.Combine(folder, "loader.log"),
                    $"{DateTime.Now:yyyy-MM-dd HH:mm:ss}  {message}{Environment.NewLine}");
            }
            catch
            {
                // Logging must never break Revit start-up.
            }
        }
    }
}
