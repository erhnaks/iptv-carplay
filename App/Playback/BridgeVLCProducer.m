#import "BridgeVLCProducer.h"
#import <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <MobileVLCKit/MobileVLCKit.h>
#else
#import <VLCKit/VLCKit.h>
#endif

// Public libVLC 3 API, exported by the existing MobileVLCKit binary. VLCKit's
// Objective-C stop uses stop_async, whose stopped event precedes input_Close.
// Keep this native handle from creation so no private VLCKit access is needed.
typedef struct libvlc_instance_t libvlc_instance_t;
typedef struct libvlc_media_player_t libvlc_media_player_t;
extern libvlc_media_player_t *libvlc_media_player_new(libvlc_instance_t *instance);
extern void libvlc_media_player_stop(libvlc_media_player_t *player);

@interface BridgeVLCSignals : NSObject <VLCLogging>
@property (nonatomic) VLCLogLevel level;
@property (nonatomic) NSInteger status;
@property (nonatomic) NSMutableOrderedSet<NSString *> *signals;
@end

@implementation BridgeVLCSignals
- (instancetype)init {
    if ((self = [super init])) {
        _level = kVLCLogLevelWarning;
        _signals = [NSMutableOrderedSet orderedSet];
    }
    return self;
}
- (void)handleMessage:(NSString *)message logLevel:(VLCLogLevel)level context:(VLCLogContext *)context {
    // Reduce messages immediately to a bounded vocabulary. Do not retain or
    // forward raw text: VLC messages can contain provider URLs and credentials.
    NSString *text = message.lowercaseString;
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    NSDictionary<NSString *, NSString *> *patterns = @{
        @"connection refused": @"source.connection_refused",
        @"connection failed": @"source.connection_failed",
        @"connection failure": @"source.connection_failed",
        @"cannot resolve": @"source.dns_failed",
        @"timed out": @"source.timed_out",
        @"certificate": @"source.certificate_error",
        @"authentication": @"source.authentication_error",
        @"no suitable demux": @"source.no_demux",
        @"no suitable sout": @"output.no_module",
        @"cannot create packetizer": @"output.no_packetizer",
        @"cannot create video chain": @"output.video_chain_failed",
        @"cannot open encoder": @"output.encoder_failed",
        @"cannot create chain": @"output.chain_failed",
        @"stream chain failed": @"output.chain_failed",
        @"failed to open": @"open.failed",
        @"cannot open": @"open.failed",
        @"broken pipe": @"output.broken_pipe"
    };
    for (NSString *pattern in patterns) {
        if ([text containsString:pattern]) { [labels addObject:patterns[pattern]]; }
    }
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:
        @"(?:http(?:/[0-9](?:\\.[0-9])?)?\\s+(?:(?:error|status(?: code)?)[: =]*)?|(?:error|status(?: code)?)[: =]+)([45][0-9]{2})\\b"
        options:0 error:nil];
    NSTextCheckingResult *match = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    NSInteger status = match ? [[text substringWithRange:[match rangeAtIndex:1]] integerValue] : 0;
    if (status) { [labels addObject:[NSString stringWithFormat:@"source.http_%ld", (long)status]]; }
    NSSet *modules = [NSSet setWithArray:@[@"http", @"https", @"access", @"access_http", @"access_mms",
        @"filesystem", @"file", @"main", @"mp4", @"mkv", @"ts", @"avcodec", @"x264",
        @"transcode", @"stream_out_transcode", @"stream_out_standard", @"mux_ts", @"access_output_file"]];
    if (level == kVLCLogLevelError) {
        NSString *module = context.module ?: @"other";
        if (![modules containsObject:module]) { module = @"other"; }
        [labels addObject:[@"module_error." stringByAppendingString:module]];
    }
    @synchronized (self) {
        if (status) { _status = status; }
        for (NSString *label in labels) {
            if (_signals.count < 16) { [_signals addObject:label]; }
        }
    }
}
@end

@implementation BridgeVLCProducer {
    libvlc_media_player_t *_nativePlayer;
    BridgeVLCSignals *_diagnostics;
}

- (instancetype)initWithLibrary:(VLCLibrary *)library {
    self = [super init];
    if (self) {
        _diagnostics = [BridgeVLCSignals new];
        library.loggers = @[_diagnostics];
        _nativePlayer = libvlc_media_player_new(library.instance);
        if (!_nativePlayer) { return nil; }
        // This public initializer transfers native-player ownership to VLCKit.
        _player = [[VLCMediaPlayer alloc] initWithLibVLCInstance:_nativePlayer andLibrary:library];
    }
    return self;
}

- (NSArray<NSString *> *)failureSignals {
    @synchronized (_diagnostics) { return _diagnostics.signals.array; }
}
- (NSInteger)sourceHTTPStatus {
    @synchronized (_diagnostics) { return _diagnostics.status; }
}

- (void)stopWithCompletion:(dispatch_block_t)completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        // Unlike stop_async, this joins the input and its stream-output writer.
        // The Swift owner keeps the FIFO reader and this object alive throughout.
        libvlc_media_player_stop(self->_nativePlayer);
        completion();
    });
}
@end
