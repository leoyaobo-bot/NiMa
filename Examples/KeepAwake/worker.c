#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/pwr_mgt/IOPMLib.h>
#include <errno.h>
#include <unistd.h>

#ifndef ASSERTION_LABEL
#define ASSERTION_LABEL "Happy Horse: Keep Awake"
#endif

// The runner owns stdin. Turning off the switch or losing the host closes it.
int main(void) {
    IOPMAssertionID system = 0, display = 0;
    if (IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep,
            kIOPMAssertionLevelOn, CFSTR(ASSERTION_LABEL), &system) != kIOReturnSuccess)
        return 1;
    if (IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep,
            kIOPMAssertionLevelOn, CFSTR(ASSERTION_LABEL), &display) != kIOReturnSuccess) {
        IOPMAssertionRelease(system);
        return 1;
    }
    if (write(STDOUT_FILENO, "R", 1) == 1) {
        char input;
        while (read(STDIN_FILENO, &input, 1) < 0 && errno == EINTR) {}
    }
    IOPMAssertionRelease(display);
    IOPMAssertionRelease(system);
    return 0;
}
