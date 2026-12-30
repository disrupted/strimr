import Foundation

/// Names servers and libavcodec codes the way people write them.
nonisolated enum CodecLabel {
    static func video(_ codec: String) -> String {
        switch codec.lowercased() {
        case "h264": "H.264"
        case "hevc", "h265": "HEVC"
        case "av1": "AV1"
        case "vp9": "VP9"
        case "vp8": "VP8"
        case "mpeg2video": "MPEG-2"
        case "mpeg4": "MPEG-4"
        case "vc1": "VC-1"
        case let other: other.uppercased()
        }
    }

    static func audio(_ codec: String) -> String {
        switch codec.lowercased() {
        case "truehd": "TrueHD"
        case "eac3": "E-AC-3"
        case "ac3": "AC-3"
        case "dts", "dca": "DTS"
        case "aac": "AAC"
        case "flac": "FLAC"
        case "opus": "Opus"
        case "vorbis": "Vorbis"
        case "mp3": "MP3"
        case "alac": "ALAC"
        case let other where other.hasPrefix("pcm"): "PCM"
        case let other: other.uppercased()
        }
    }

    static func subtitle(_ codec: String) -> String {
        switch codec.lowercased() {
        case "subrip", "srt": "SRT"
        case "ass", "ssa": "ASS"
        case "webvtt", "vtt": "WebVTT"
        case "hdmv_pgs_subtitle", "pgs", "pgssub": "PGS"
        case "dvd_subtitle", "dvdsub", "vobsub": "VobSub"
        case "dvb_subtitle", "dvbsub": "DVB"
        case "mov_text": "TX3G"
        case let other: other.uppercased()
        }
    }

    static func colorSpace(_ name: String) -> String {
        switch name.lowercased() {
        case "bt2020nc", "bt2020c", "bt2020": "BT.2020"
        case "bt709": "BT.709"
        case "smpte170m", "bt470bg", "bt601": "BT.601"
        case let other: other
        }
    }

    static func colorTransfer(_ name: String) -> String {
        switch name.lowercased() {
        case "smpte2084": "PQ"
        case "arib-std-b67": "HLG"
        case "bt709": "BT.709"
        case let other: other
        }
    }
}
