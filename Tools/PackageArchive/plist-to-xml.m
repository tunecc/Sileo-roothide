// The bootstrap shell opens the workspace paths. This SDK tool only handles bytes.
#import <Foundation/Foundation.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        NSMutableData *input = [NSMutableData data];
        unsigned char buffer[16384];
        size_t count;
        while ((count = fread(buffer, 1, sizeof(buffer), stdin)) > 0) {
            [input appendBytes:buffer length:count];
        }
        if (ferror(stdin)) {
            perror("Reading plist");
            return 1;
        }

        NSError *error = nil;
        id plist = [NSPropertyListSerialization propertyListWithData:input options:0 format:NULL error:&error];
        NSData *xml = plist ? [NSPropertyListSerialization dataWithPropertyList:plist
                                        format:NSPropertyListXMLFormat_v1_0 options:0 error:&error] : nil;
        if (!xml) {
            fprintf(stderr, "Cannot convert plist to XML: %s\n", error.localizedDescription.UTF8String);
            return 1;
        }
        if (fwrite(xml.bytes, 1, xml.length, stdout) != xml.length || fflush(stdout) != 0) {
            perror("Writing XML");
            return 1;
        }
        return 0;
    }
}
