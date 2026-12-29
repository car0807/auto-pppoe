using System;
using System.Diagnostics;
using System.IO;

internal static class Launcher
{
    private static int Main(string[] args)
    {
        string mode = args.Length == 0 ? "Manager" : args[0];
        switch (mode)
        {
            case "Manager":
            case "DialOnce":
            case "Watchdog":
            case "WakeReconnect":
                break;
            default:
                return 2;
        }

        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string shell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0");
        var info = new ProcessStartInfo(Path.Combine(shell, "powershell.exe"),
            "-NoLogo -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File \"" +
            Path.Combine(dir, mode + ".ps1") + "\"");
        info.UseShellExecute = false;
        info.CreateNoWindow = true;
        info.WorkingDirectory = dir;
        info.EnvironmentVariables["PSModulePath"] = Path.Combine(shell, "Modules");
        using (var child = Process.Start(info))
        {
            // Keep scheduled tasks attached to the worker and propagate failures.
            if (mode == "Manager") return 0;
            child.WaitForExit();
            return child.ExitCode;
        }
    }
}
