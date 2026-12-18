using System;
using NAudio.CoreAudioApi;

sealed class AudioRoute : IDisposable
{
    readonly MMDeviceEnumerator devices = new();
    readonly MMDevice speaker;
    bool changed;

    public AudioRoute()
    {
        speaker = devices.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
        try
        {
            if (!speaker.AudioEndpointVolume.Mute)
            {
                speaker.AudioEndpointVolume.Mute = true;
                changed = true;
            }
            Verify();
        }
        catch { Dispose(); throw; }
    }
    public void Verify()
    {
        using var current = devices.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
        if (current.ID != speaker.ID || !speaker.AudioEndpointVolume.Mute)
            throw new InvalidOperationException("La sortie locale a changé. Partage arrêté.");
    }
    public void Restore()
    {
        if (!changed) return;
        try { speaker.AudioEndpointVolume.Mute = false; changed = false; }
        catch (System.Runtime.InteropServices.COMException) { /* Disconnected device */ }
    }
    public void Dispose()
    {
        Restore();
        speaker.Dispose();
        devices.Dispose();
    }
}
