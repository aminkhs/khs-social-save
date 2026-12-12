using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;

namespace KhsSaveWindows.Services;

/// <summary>
/// Losslessly muxes an adaptive H.264 MP4 video stream and an AAC M4A audio stream into a
/// single standard MP4 file on Windows:
/// 1. Uses ffmpeg if available (next to the exe, in data/, or on PATH) with `-c copy`
/// 2. Otherwise uses built-in Windows Media Foundation (mfplat.dll + mfreadwrite.dll)
///    in lossless compressed-sample passthrough mode (zero external dependencies, works on Windows 10/11).
/// </summary>
public static class WindowsMp4Muxer
{
    public static bool TryMux(string videoPath, string audioPath, string outputPath, string? extraSearchDir = null)
    {
        if (!File.Exists(videoPath) || !File.Exists(audioPath)) return false;

        try
        {
            if (File.Exists(outputPath)) File.Delete(outputPath);
        }
        catch { }

        // Strategy 1: ffmpeg (-c copy) if installed on system or placed beside the portable app
        if (TryMuxWithFfmpeg(videoPath, audioPath, outputPath, extraSearchDir))
        {
            return File.Exists(outputPath) && new FileInfo(outputPath).Length > 0;
        }

        // Strategy 2: Built-in Windows Media Foundation lossless passthrough muxer
        try
        {
            if (File.Exists(outputPath)) File.Delete(outputPath);
            if (TryMuxWithMediaFoundation(videoPath, audioPath, outputPath))
            {
                return File.Exists(outputPath) && new FileInfo(outputPath).Length > 0;
            }
        }
        catch { }

        return false;
    }

    private static bool TryMuxWithFfmpeg(string videoPath, string audioPath, string outputPath, string? extraSearchDir)
    {
        var candidates = new List<string>();
        var baseDir = AppContext.BaseDirectory;
        candidates.Add(Path.Combine(baseDir, "ffmpeg.exe"));
        if (!string.IsNullOrWhiteSpace(extraSearchDir))
            candidates.Add(Path.Combine(extraSearchDir, "ffmpeg.exe"));
        candidates.Add("ffmpeg");

        foreach (var exe in candidates)
        {
            if (exe != "ffmpeg" && !File.Exists(exe)) continue;
            try
            {
                var psi = new ProcessStartInfo
                {
                    FileName = exe,
                    Arguments = $"-y -i \"{videoPath}\" -i \"{audioPath}\" -c copy -movflags +faststart \"{outputPath}\"",
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    RedirectStandardError = true,
                    RedirectStandardOutput = true
                };
                using var proc = Process.Start(psi);
                if (proc == null) continue;
                proc.WaitForExit(180_000);
                if (proc.ExitCode == 0 && File.Exists(outputPath) && new FileInfo(outputPath).Length > 0)
                    return true;
            }
            catch { }
        }
        return false;
    }

    // ==================== WINDOWS MEDIA FOUNDATION LOSSLESS MUXER ====================

    private const uint MF_VERSION = 0x00020070;
    private const uint MFSTARTUP_NOSOCKET = 1;
    private const uint MF_SOURCE_READER_FIRST_VIDEO_STREAM = 0xFFFFFFFC;
    private const uint MF_SOURCE_READER_FIRST_AUDIO_STREAM = 0xFFFFFFFD;
    private const uint MF_SOURCE_READER_ALL_STREAMS = 0xFFFFFFFE;
    private const uint MF_SOURCE_READERF_ENDOFSTREAM = 0x00000002;

    [DllImport("mfplat.dll", ExactSpelling = true)]
    private static extern int MFStartup(uint version, uint dwFlags);

    [DllImport("mfplat.dll", ExactSpelling = true)]
    private static extern int MFShutdown();

    [DllImport("mfreadwrite.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern int MFCreateSourceReaderFromURL(
        [MarshalAs(UnmanagedType.LPWStr)] string pwszURL,
        IntPtr pAttributes,
        out IMFSourceReader ppSourceReader);

    [DllImport("mfreadwrite.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern int MFCreateSinkWriterFromURL(
        [MarshalAs(UnmanagedType.LPWStr)] string pwszOutputURL,
        IntPtr pByteStream,
        IntPtr pAttributes,
        out IMFSinkWriter ppSinkWriter);

    [ComImport, Guid("70ae66f2-c809-4e4f-8915-bdcb406b7993"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IMFSourceReader
    {
        [PreserveSig] int GetStreamSelection(uint dwStreamIndex, [MarshalAs(UnmanagedType.Bool)] out bool pfSelected);
        [PreserveSig] int SetStreamSelection(uint dwStreamIndex, [MarshalAs(UnmanagedType.Bool)] bool fSelected);
        [PreserveSig] int GetNativeMediaType(uint dwStreamIndex, uint dwMediaTypeIndex, out IntPtr ppMediaType);
        [PreserveSig] int GetCurrentMediaType(uint dwStreamIndex, out IntPtr ppMediaType);
        [PreserveSig] int SetCurrentMediaType(uint dwStreamIndex, IntPtr pdwReserved, IntPtr pMediaType);
        [PreserveSig] int SetCurrentPosition(ref Guid guidTimeFormat, IntPtr varPosition);
        [PreserveSig] int ReadSample(uint dwStreamIndex, uint dwControlFlags, out uint pdwActualStreamIndex, out uint pdwStreamFlags, out long pllTimestamp, out IntPtr ppSample);
        [PreserveSig] int Flush(uint dwStreamIndex);
        [PreserveSig] int GetServiceForStream(uint dwStreamIndex, ref Guid guidService, ref Guid riid, out IntPtr ppvObject);
        [PreserveSig] int GetPresentationAttribute(uint dwStreamIndex, ref Guid guidAttribute, IntPtr pvarAttribute);
    }

    [ComImport, Guid("3137f1cd-fe5e-4805-a5d8-fb477448cb3d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IMFSinkWriter
    {
        [PreserveSig] int AddStream(IntPtr pTargetMediaType, out uint pdwStreamIndex);
        [PreserveSig] int SetInputMediaType(uint dwStreamIndex, IntPtr pInputMediaType, IntPtr pEncodingParameters);
        [PreserveSig] int BeginWriting();
        [PreserveSig] int WriteSample(uint dwStreamIndex, IntPtr pSample);
        [PreserveSig] int SendStreamTick(uint dwStreamIndex, long llTimestamp);
        [PreserveSig] int PlaceMarker(uint dwMarkerType, uint dwStreamIndex, IntPtr pvContext);
        [PreserveSig] int NotifyEndOfSegment(uint dwStreamIndex);
        [PreserveSig] int Flush(uint dwStreamIndex);
        [PreserveSig] int Finalize();
        [PreserveSig] int GetServiceForStream(uint dwStreamIndex, ref Guid guidService, ref Guid riid, out IntPtr ppvObject);
        [PreserveSig] int GetStatistics(uint dwStreamIndex, IntPtr pStats);
    }

    private static bool TryMuxWithMediaFoundation(string videoPath, string audioPath, string outputPath)
    {
        int hr = MFStartup(MF_VERSION, MFSTARTUP_NOSOCKET);
        if (hr < 0) return false;

        IMFSourceReader? videoReader = null;
        IMFSourceReader? audioReader = null;
        IMFSinkWriter? writer = null;
        IntPtr videoType = IntPtr.Zero;
        IntPtr audioType = IntPtr.Zero;

        try
        {
            if (MFCreateSourceReaderFromURL(videoPath, IntPtr.Zero, out videoReader) < 0) return false;
            if (MFCreateSourceReaderFromURL(audioPath, IntPtr.Zero, out audioReader) < 0) return false;

            videoReader.SetStreamSelection(MF_SOURCE_READER_ALL_STREAMS, false);
            videoReader.SetStreamSelection(MF_SOURCE_READER_FIRST_VIDEO_STREAM, true);
            audioReader.SetStreamSelection(MF_SOURCE_READER_ALL_STREAMS, false);
            audioReader.SetStreamSelection(MF_SOURCE_READER_FIRST_AUDIO_STREAM, true);

            if (videoReader.GetNativeMediaType(MF_SOURCE_READER_FIRST_VIDEO_STREAM, 0, out videoType) < 0 || videoType == IntPtr.Zero)
                return false;
            if (audioReader.GetNativeMediaType(MF_SOURCE_READER_FIRST_AUDIO_STREAM, 0, out audioType) < 0 || audioType == IntPtr.Zero)
                return false;

            // Keep native compressed formats on both readers (zero transcoding!)
            if (videoReader.SetCurrentMediaType(MF_SOURCE_READER_FIRST_VIDEO_STREAM, IntPtr.Zero, videoType) < 0)
                return false;
            if (audioReader.SetCurrentMediaType(MF_SOURCE_READER_FIRST_AUDIO_STREAM, IntPtr.Zero, audioType) < 0)
                return false;

            if (MFCreateSinkWriterFromURL(outputPath, IntPtr.Zero, IntPtr.Zero, out writer) < 0)
                return false;

            if (writer.AddStream(videoType, out uint outVideoStream) < 0) return false;
            if (writer.AddStream(audioType, out uint outAudioStream) < 0) return false;

            if (writer.SetInputMediaType(outVideoStream, videoType, IntPtr.Zero) < 0) return false;
            if (writer.SetInputMediaType(outAudioStream, audioType, IntPtr.Zero) < 0) return false;

            if (writer.BeginWriting() < 0) return false;

            // Interleave video & audio samples chronologically by timestamp so MP4 playback stays tightly synced
            bool vDone = false, aDone = false;
            IntPtr vSample = IntPtr.Zero, aSample = IntPtr.Zero;
            long vTs = long.MaxValue, aTs = long.MaxValue;

            static bool ReadNext(IMFSourceReader reader, uint streamIdx, out IntPtr sample, out long ts)
            {
                sample = IntPtr.Zero;
                ts = long.MaxValue;
                while (true)
                {
                    int r = reader.ReadSample(streamIdx, 0, out _, out uint flags, out long stamp, out IntPtr smp);
                    if (r < 0) return false;
                    if ((flags & MF_SOURCE_READERF_ENDOFSTREAM) != 0)
                    {
                        if (smp != IntPtr.Zero) Marshal.Release(smp);
                        return false;
                    }
                    if (smp != IntPtr.Zero)
                    {
                        sample = smp;
                        ts = stamp;
                        return true;
                    }
                }
            }

            vDone = !ReadNext(videoReader, MF_SOURCE_READER_FIRST_VIDEO_STREAM, out vSample, out vTs);
            aDone = !ReadNext(audioReader, MF_SOURCE_READER_FIRST_AUDIO_STREAM, out aSample, out aTs);

            try
            {
                while (!vDone || !aDone)
                {
                    bool pickVideo = !vDone && (aDone || vTs <= aTs);
                    if (pickVideo)
                    {
                        int wr = writer.WriteSample(outVideoStream, vSample);
                        Marshal.Release(vSample);
                        vSample = IntPtr.Zero;
                        if (wr < 0) return false;
                        vDone = !ReadNext(videoReader, MF_SOURCE_READER_FIRST_VIDEO_STREAM, out vSample, out vTs);
                    }
                    else
                    {
                        int wr = writer.WriteSample(outAudioStream, aSample);
                        Marshal.Release(aSample);
                        aSample = IntPtr.Zero;
                        if (wr < 0) return false;
                        aDone = !ReadNext(audioReader, MF_SOURCE_READER_FIRST_AUDIO_STREAM, out aSample, out aTs);
                    }
                }
            }
            finally
            {
                if (vSample != IntPtr.Zero) Marshal.Release(vSample);
                if (aSample != IntPtr.Zero) Marshal.Release(aSample);
            }

            return writer.Finalize() >= 0;
        }
        finally
        {
            if (videoType != IntPtr.Zero) Marshal.Release(videoType);
            if (audioType != IntPtr.Zero) Marshal.Release(audioType);
            if (writer != null) Marshal.ReleaseComObject(writer);
            if (audioReader != null) Marshal.ReleaseComObject(audioReader);
            if (videoReader != null) Marshal.ReleaseComObject(videoReader);
            MFShutdown();
        }
    }
}
