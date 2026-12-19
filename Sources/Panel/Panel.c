#include "Panel.h"
#include <IOKit/ps/IOPSKeys.h>
#include <IOKit/ps/IOPowerSources.h>

int PanelPower(void) {
    CFTypeRef snapshot = IOPSCopyPowerSourcesInfo();
    if (!snapshot) return -1;
    CFStringRef source = IOPSGetProvidingPowerSourceType(snapshot);
    int result = -1;
    if (source && CFEqual(source, CFSTR(kIOPSACPowerValue))) result = 1;
    if (source && CFEqual(source, CFSTR(kIOPSBatteryPowerValue))) result = 0;
    CFRelease(snapshot);
    return result;
}
