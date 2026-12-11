// Fake the drawable provider. The two tested methods are extracted at build time.
#import <Foundation/Foundation.h>
#include <atomic>
#include <cassert>
#include <chrono>
#include <future>
#include <mutex>
#include <thread>
using namespace std;
using namespace std::chrono_literals;

struct Probe {
    atomic<unsigned> requests{0}, destroyed{0};
    promise<void> firstEntered, resume, secondStarted, secondReturned;
    bool overlap = true;
    unsigned invalid = 0;
    bool empty = false;
};
static Probe *probe;

@class Token;
@protocol CAMetalDrawable <NSObject>
@property(readonly) Token *texture;
@end
@interface Token : NSObject<CAMetalDrawable> {
@public NSUInteger pixelFormat;
}
@property(readonly) NSUInteger pixelFormat;
@end
@implementation Token
- (Token *)texture { return self; }
- (NSUInteger)pixelFormat { return pixelFormat; }
- (void)dealloc { ++probe->destroyed; [super dealloc]; }
@end

@interface Provider : NSObject
- (id<CAMetalDrawable>)nextDrawable;
@end
@implementation Provider
- (id<CAMetalDrawable>)nextDrawable {
    unsigned request = ++probe->requests;
    if (request == 1 && probe->overlap) {
        probe->firstEntered.set_value();
        assert(probe->resume.get_future().wait_for(5s) == future_status::ready);
    }
    if (probe->empty) return nil;
    Token *token = [[[Token alloc] init] autorelease];
    token->pixelFormat = request > probe->invalid ? 1 : 0;
    return token;
}
@end

struct Swapchain {
    Provider *layer = [Provider new];
    ~Swapchain() { [layer release]; }
    Provider *getCAMetalLayer() { return layer; }
    uint32_t getImageCount() { return 3; }
};
enum { VK_ERROR_OUT_OF_DATE_KHR = -1, VK_ERROR_OUT_OF_POOL_MEMORY = -2 };
struct MVKPresentableSwapchainImage {
    Swapchain *_swapchain;
    mutex _drawableLock;
    bool _mtlTextureHeadless = false;
    id<CAMetalDrawable> _mtlDrawable = nil;
    int result = 0;
    struct Stats { struct Queue { int retrieveCAMetalDrawable = 0; } queue; } stats;
    Stats& getPerformanceStats() { return stats; }
    uint64_t getPerformanceTimestamp() { return 0; }
    void addPerformanceInterval(int, uint64_t) {}
    int reportError(int error, const char *, ...) { return error; }
    void setConfigurationResult(int error) { result = error; }
    explicit MVKPresentableSwapchainImage(Swapchain *s) : _swapchain(s) {}
    id<CAMetalDrawable> getCAMetalDrawable();
    void releaseMetalDrawable();
};
#include "methods.inc"

static void race(bool patched) {
    Probe p;
    probe = &p;
    Swapchain sc;
    MVKPresentableSwapchainImage image(&sc);
    id<CAMetalDrawable> a = nil, b = nil;
    thread first([&] { @autoreleasepool { a = image.getCAMetalDrawable(); } });
    assert(p.firstEntered.get_future().wait_for(3s) == future_status::ready);
    thread second([&] {
        @autoreleasepool {
            // The provider is still paused. Verify the patched lock is already
            // held by A at the instant B reaches the getter.
            if (patched) assert(!image._drawableLock.try_lock());
            p.secondStarted.set_value();
            b = image.getCAMetalDrawable();
            p.secondReturned.set_value();
        }
    });
    assert(p.secondStarted.get_future().wait_for(3s) == future_status::ready);
    // The original lets B complete while A is still in the provider. Only then
    // may A overwrite B's drawable, so there are no concurrent pointer writes.
    auto state = p.secondReturned.get_future().wait_for(patched ? 25ms : 3000ms);
    assert(state == (patched ? future_status::timeout : future_status::ready));
    assert(p.requests == (patched ? 1u : 2u));
    p.resume.set_value();
    first.join();
    second.join();
    assert(a && b && (a == b) == patched && image._mtlDrawable == a);
    assert(p.requests == (patched ? 1u : 2u) && p.destroyed == 0);
    image.releaseMetalDrawable();
    assert(!image._mtlDrawable && p.destroyed == 1);
    if (!patched) [b release]; // Balance the original getter's lost retain in the test.
    assert(p.destroyed == p.requests);
    assert(image.getCAMetalDrawable()); // A new acquire must fetch again.
    assert(p.requests == (patched ? 2u : 3u));
    image.releaseMetalDrawable();
    assert(p.destroyed == p.requests && !image.result);
}

static void retries(unsigned invalid, bool empty, int expected) {
    Probe p;
    probe = &p;
    p.overlap = false;
    p.invalid = invalid;
    p.empty = empty;
    Swapchain sc;
    MVKPresentableSwapchainImage image(&sc);
    image._mtlTextureHeadless = true;
    assert(!image.getCAMetalDrawable() && p.requests == 0);
    image._mtlTextureHeadless = false;
    auto dr = image.getCAMetalDrawable();
    assert(bool(dr) == (expected == 0) && image.result == expected);
    assert(p.requests == (expected ? 3u : invalid + 1));
    image.releaseMetalDrawable();
    assert(p.destroyed == (empty ? 0u : p.requests.load()));
}
int main(int argc, char **argv) {
    assert(argc == 2);
    bool patched = strcmp(argv[1], "patched") == 0;
    @autoreleasepool {
        for (int i = 0; i < 32; ++i) race(patched);
        retries(1, false, 0);
        retries(3, false, VK_ERROR_OUT_OF_DATE_KHR);
        retries(0, true, VK_ERROR_OUT_OF_POOL_MEMORY);
    }
    printf("%s met expectations in 32/32 trials. Provider calls per pair = %d. Orphaned retains after release = %d. "
           "Reacquire, headless, invalid-format retry, invalid-format exhaustion, and nil exhaustion passed.\n",
           argv[1], patched ? 1 : 2, patched ? 0 : 1);
}
