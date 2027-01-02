#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// Blocks retain their native inputs, never a Zig Window/Tab pointer. Resolve
// browser ownership again when an asynchronous file picker finishes.
void origami_document_open(void *native, void (*done)(void *, void *)) {
    NSWindow *window = (__bridge NSWindow *)native;
    if (window.attachedSheet) return;
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseFiles = YES;
    panel.allowedContentTypes = @[];
    panel.canChooseDirectories = NO;
    panel.allowsMultipleSelection = YES;
    [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        if (response == NSModalResponseOK) done((__bridge void *)window, (__bridge void *)panel.URLs);
    }];
}

static void documentError(NSWindow *window, NSError *error) {
    if (error && window.visible && !window.attachedSheet)
        [[NSAlert alertWithError:error] beginSheetModalForWindow:window completionHandler:nil];
}

// Private WebKit SPI, present on macOS: a displayed PDF's web archive holds
// only the plugin's wrapper HTML, so save the main resource bytes instead.
@interface WKWebView (OrigamiDocuments)
- (BOOL)_isDisplayingPDF;
- (void)_getMainResourceDataWithCompletionHandler:(void (^)(NSData *, NSError *))completionHandler;
@end

static BOOL displaysPDF(WKWebView *web) {
    return [web respondsToSelector:@selector(_isDisplayingPDF)] && [web respondsToSelector:@selector(_getMainResourceDataWithCompletionHandler:)] && [web _isDisplayingPDF];
}

static NSError *documentFailure(NSString *message, NSString *suggestion) {
    return [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:@{
        NSLocalizedDescriptionKey: message,
        NSLocalizedRecoverySuggestionErrorKey: suggestion,
    }];
}

static NSString *documentFilename(NSString *name) {
    name = [[name componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/:\n\r"]] componentsJoinedByString:@"-"];
    return name.length ? name : @"Untitled";
}

static void presentDocumentSave(NSWindow *window, NSString *extension, NSString *name, NSData *data) {
    if (!window.visible || window.attachedSheet) return;
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.allowedContentTypes = @[[UTType typeWithFilenameExtension:extension]];
    panel.nameFieldStringValue = [documentFilename(name) stringByAppendingPathExtension:extension];
    [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        if (response != NSModalResponseOK) return;
        NSError *error = nil;
        // What a page wrote is the web's, as a download is: a web archive
        // opens as the page it was, scripts included. The mark tells whatever
        // opens the file where it came from.
        if ([data writeToURL:panel.URL options:NSDataWritingAtomic error:&error])
            [panel.URL setResourceValue:@{(__bridge NSString *)kLSQuarantineTypeKey: (__bridge NSString *)kLSQuarantineTypeWebDownload} forKey:NSURLQuarantinePropertiesKey error:nil];
        documentError(window, error);
    }];
}

// Captures the document before presenting the panel: switching or navigating
// the original tab must not save a different document under this filename.
void origami_document_save(void *view, void *native) {
    WKWebView *web = (__bridge WKWebView *)view;
    NSWindow *window = (__bridge NSWindow *)native;
    if (!web || window.attachedSheet) return;
    if (displaysPDF(web)) {
        // WebKit's copy of a PDF can't be trusted while the page loads: it is
        // partial, or full length with unfilled ranges for a linearized PDF.
        // Once loading stops it is the complete response body, or empty when
        // the load failed or was stopped.
        NSError *loading = documentFailure(@"The PDF can't be saved while the page is loading.", @"Try again when it has finished loading.");
        if (web.loading) { documentError(window, loading); return; }
        // The URL's file name when it is a PDF's, otherwise the page title.
        // A root path's last component is "/", which names no file.
        NSString *file = web.URL.path.lastPathComponent;
        BOOL named = file.length && ![file isEqualToString:@"/"] && [file.pathExtension caseInsensitiveCompare:@"pdf"] == NSOrderedSame;
        NSString *name = named ? file.stringByDeletingPathExtension : web.title;
        [web _getMainResourceDataWithCompletionHandler:^(NSData *data, NSError *error) {
            if (!error && web.loading) error = loading;
            if (!error && !data.length) error = documentFailure(@"The PDF wasn't saved because it didn't finish loading.", @"Reload the page, then try saving again.");
            if (error) documentError(window, error);
            else presentDocumentSave(window, @"pdf", name, data);
        }];
        return;
    }
    NSString *title = web.title;
    [web createWebArchiveDataWithCompletionHandler:^(NSData *data, NSError *error) {
        if (error || !data.length) documentError(window, error);
        else presentDocumentSave(window, @"webarchive", title, data);
    }];
}

void origami_document_print(void *view, void *native) {
    WKWebView *web = (__bridge WKWebView *)view;
    NSWindow *window = (__bridge NSWindow *)native;
    if (!web || window.attachedSheet) return;
    NSPrintOperation *operation = [web printOperationWithPrintInfo:[NSPrintInfo.sharedPrintInfo copy]];
    operation.showsPrintPanel = YES;
    operation.showsProgressPanel = YES;
    [operation runOperationModalForWindow:window delegate:nil didRunSelector:NULL contextInfo:NULL];
}
