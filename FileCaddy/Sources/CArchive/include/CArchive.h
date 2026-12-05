// The parts of libarchive's API that FileCaddy's Zip & Unzip uses.
//
// libarchive is BSD-licensed (2-clause; Copyright (c) 2003-2018 Tim Kientzle and the libarchive
// authors). macOS ships it as /usr/lib/libarchive.2.dylib and the SDK has libarchive.tbd to link
// against, but not its headers, so these declarations follow libarchive 3.x's archive.h and
// archive_entry.h. Every function here has been in libarchive since 3.2 (macOS 10.13 and later).

#ifndef FILECADDY_CARCHIVE_H
#define FILECADDY_CARCHIVE_H

#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>
#include <time.h>

struct archive;
struct archive_entry;

#define FC_ARCHIVE_EOF 1
#define FC_ARCHIVE_OK 0
#define FC_ARCHIVE_RETRY (-10)
#define FC_ARCHIVE_WARN (-20)
#define FC_ARCHIVE_FAILED (-25)
#define FC_ARCHIVE_FATAL (-30)

// File types, as archive_entry_filetype() returns them (AE_IF* in archive_entry.h).
#define FC_AE_IFMT 0170000
#define FC_AE_IFREG 0100000
#define FC_AE_IFLNK 0120000
#define FC_AE_IFDIR 0040000

int archive_version_number(void);
int archive_errno(struct archive *);
const char *archive_error_string(struct archive *);
const char *archive_format_name(struct archive *);
int64_t archive_filter_bytes(struct archive *, int);

// Reading
struct archive *archive_read_new(void);
int archive_read_support_filter_all(struct archive *);
int archive_read_support_format_all(struct archive *);
int archive_read_support_format_raw(struct archive *);
int archive_read_add_passphrase(struct archive *, const char *);
int archive_read_open_filename(struct archive *, const char *filename, size_t block_size);
/// `filenames` must end with NULL; they're read in order, as one stream (multi-volume RAR).
int archive_read_open_filenames(struct archive *, const char **filenames, size_t block_size);
int archive_read_next_header(struct archive *, struct archive_entry **);
ssize_t archive_read_data(struct archive *, void *buffer, size_t size);
int archive_read_data_skip(struct archive *);
int archive_read_close(struct archive *);
int archive_read_free(struct archive *);

// Writing
struct archive *archive_write_new(void);
int archive_write_set_format_zip(struct archive *);
int archive_write_set_format_7zip(struct archive *);
int archive_write_set_options(struct archive *, const char *options);
int archive_write_set_passphrase(struct archive *, const char *passphrase);
int archive_write_open_filename(struct archive *, const char *filename);
int archive_write_header(struct archive *, struct archive_entry *);
ssize_t archive_write_data(struct archive *, const void *buffer, size_t size);
int archive_write_finish_entry(struct archive *);
int archive_write_close(struct archive *);
int archive_write_free(struct archive *);

// Entries
struct archive_entry *archive_entry_new(void);
void archive_entry_free(struct archive_entry *);
const char *archive_entry_pathname(struct archive_entry *);
const char *archive_entry_pathname_utf8(struct archive_entry *);
const char *archive_entry_symlink(struct archive_entry *);
const char *archive_entry_symlink_utf8(struct archive_entry *);
const char *archive_entry_hardlink(struct archive_entry *);
const char *archive_entry_hardlink_utf8(struct archive_entry *);
mode_t archive_entry_filetype(struct archive_entry *);
mode_t archive_entry_perm(struct archive_entry *);
int64_t archive_entry_size(struct archive_entry *);
time_t archive_entry_mtime(struct archive_entry *);
int archive_entry_mtime_is_set(struct archive_entry *);
int archive_entry_is_encrypted(struct archive_entry *);
void archive_entry_set_pathname_utf8(struct archive_entry *, const char *);
void archive_entry_set_filetype(struct archive_entry *, unsigned int);
void archive_entry_set_perm(struct archive_entry *, mode_t);
void archive_entry_set_size(struct archive_entry *, int64_t);
void archive_entry_set_mtime(struct archive_entry *, time_t, long);

// FileCaddy helpers (CArchive.c)

/// Switches this thread to a UTF-8 character set, so libarchive reads and writes non-ASCII file
/// names correctly whatever the process locale is ("C" in apps and command-line tools). Returns
/// the previous thread locale, to pass to fc_archive_restore_locale.
void *fc_archive_use_utf8(void);
void fc_archive_restore_locale(void *previous);

#endif
