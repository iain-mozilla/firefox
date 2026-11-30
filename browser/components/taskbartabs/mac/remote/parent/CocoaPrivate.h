/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef ParentCocoaPrivate_h
#define ParentCocoaPrivate_h

#include <objc/NSObject.h>
extern "C" {
typedef NSInteger CGSConnection;
extern CGSConnection _CGSDefaultConnection(void);
};

using CAContextID = uint32_t;

@interface CAContext : NSObject

+ (id)contextWithCGSConnection:(CAContextID)contextId options:(NSDictionary*)optionsDict;
@property(readonly) CAContextID contextId;
@property(retain) CALayer* layer;
@end

#endif