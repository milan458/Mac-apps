#include "CArchive.h"

#include <locale.h>
#include <pthread.h>
#include <xlocale.h>

static locale_t utf8_locale;
static pthread_once_t utf8_once = PTHREAD_ONCE_INIT;

static void make_utf8_locale(void) {
    utf8_locale = newlocale(LC_CTYPE_MASK, "UTF-8", NULL);
    if (utf8_locale == NULL) utf8_locale = newlocale(LC_CTYPE_MASK, "en_US.UTF-8", NULL);
}

void *fc_archive_use_utf8(void) {
    pthread_once(&utf8_once, make_utf8_locale);
    if (utf8_locale == NULL) return NULL;
    return (void *)uselocale(utf8_locale);
}

void fc_archive_restore_locale(void *previous) {
    if (previous == NULL) return;
    uselocale((locale_t)previous);
}
