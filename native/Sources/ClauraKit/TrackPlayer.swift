import AVFoundation

/// The owner plays one local track for all active standalone sessions.
final class TrackPlayer {
    private var player: AVAudioPlayer?
    private var current:String?
    private var target:Float=0
    private var stopAt:Double?
    private var retryAt:Double=0
    var running:Bool { player != nil }

    func apply(_ config:Atmosphere,root:URL,active:Bool,at time:Double) {
        guard active,config.enabled,!config.muted,config.volume>0,config.engine=="mp3" else {
            guard let player else { return }
            if let stopAt {
                if time>=stopAt { player.stop();self.player=nil;self.stopAt=nil;current=nil }
            } else {
                player.setVolume(0,fadeDuration:0.45)
                stopAt=time+0.5
            }
            return
        }
        let volume=Float(config.volume/100)
        if current != config.sound || player==nil {
            guard time>=retryAt else { return }
            retryAt=time+2
            let file=root.appendingPathComponent("sounds").appendingPathComponent(config.sound+".mp3")
            player?.stop()
            current=nil;player=nil
            guard let source=try? AVAudioPlayer(contentsOf:file) else { return }
            source.volume=0
            source.numberOfLoops = -1
            guard source.play() else { return }
            current=config.sound
            player=source
            retryAt=0
            stopAt=nil
            source.setVolume(volume,fadeDuration:0.5)
        } else if stopAt != nil || target != volume {
            stopAt=nil
            player?.setVolume(volume,fadeDuration:0.2)
        }
        target=volume
    }
}
