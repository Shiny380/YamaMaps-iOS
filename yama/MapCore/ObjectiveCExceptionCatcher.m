#import "ObjectiveCExceptionCatcher.h"

BOOL CatchObjCExceptionVoid(void (^tryBlock)(void), NSError * _Nullable __autoreleasing *error) {
    @try {
        tryBlock();
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:@"ObjectiveCExceptionCatcher"
                                         code:1
                                     userInfo:@{
                                         NSLocalizedDescriptionKey: exception.reason ?: exception.name,
                                         @"exceptionName": exception.name,
                                         @"exceptionReason": exception.reason ?: @""
                                     }];
        }
        return NO;
    }
}

id _Nullable CatchObjCExceptionObject(id _Nullable (^tryBlock)(void), NSError * _Nullable __autoreleasing *error) {
    @try {
        return tryBlock();
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:@"ObjectiveCExceptionCatcher"
                                         code:1
                                     userInfo:@{
                                         NSLocalizedDescriptionKey: exception.reason ?: exception.name,
                                         @"exceptionName": exception.name,
                                         @"exceptionReason": exception.reason ?: @""
                                     }];
        }
        return nil;
    }
}
