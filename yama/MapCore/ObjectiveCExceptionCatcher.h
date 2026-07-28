#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT BOOL CatchObjCExceptionVoid(NS_NOESCAPE void (^tryBlock)(void), NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT id _Nullable CatchObjCExceptionObject(NS_NOESCAPE id _Nullable (^tryBlock)(void), NSError * _Nullable * _Nullable error);

NS_ASSUME_NONNULL_END
