#import <Foundation/Foundation.h>

@class VLCMediaPlayer, VLCLibrary;

NS_ASSUME_NONNULL_BEGIN

/// A single stream-output player with an actual input-shutdown completion.
@interface BridgeVLCProducer : NSObject
@property (nonatomic, readonly) VLCMediaPlayer *player;
/// Fixed diagnostic labels only; never raw VLC messages or source URLs.
@property (nonatomic, readonly) NSArray<NSString *> *failureSignals;
@property (nonatomic, readonly) NSInteger sourceHTTPStatus;
- (nullable instancetype)initWithLibrary:(VLCLibrary *)library;
- (instancetype)init NS_UNAVAILABLE;
- (void)stopWithCompletion:(dispatch_block_t)completion;
@end

NS_ASSUME_NONNULL_END
