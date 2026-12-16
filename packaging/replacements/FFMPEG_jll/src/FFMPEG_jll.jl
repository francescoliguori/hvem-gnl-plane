# Empty replacement: the program does not record videos, and FFmpeg has codecs whose licences do not allow redistribution together.
module FFMPEG_jll
ffmpeg(args...; kw...) = error("video recording is not available in this program")
ffprobe(args...; kw...) = ffmpeg()
is_available() = false
export ffmpeg, ffprobe
end
