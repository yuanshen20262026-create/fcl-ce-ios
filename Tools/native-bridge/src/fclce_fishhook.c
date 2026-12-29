/*
 * Mach-O 符号重绑定最小实现（BSD-3-Clause，第一方原创，参照 fishhook 公开算法）。
 *
 * Copyright (c) 2026 FCL-CE contributors. All rights reserved.
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions are met:
 * 1. Redistributions of source code must retain the above copyright notice,
 *    this list of conditions and the following disclaimer.
 * 2. Redistributions in binary form must reproduce the above copyright notice,
 *    this list of conditions and the following disclaimer in the documentation
 *    and/or other materials provided with the distribution.
 * 3. Neither the name of the copyright holder nor the names of its contributors
 *    may be used to endorse or promote products derived from this software
 *    without specific prior written permission.
 * THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
 * AND ANY EXPRESS OR IMPLIED WARRANTIES ARE DISCLAIMED.
 *
 * 上游 Amethyst-iOS Natives/external/fishhook 为 git submodule，固定 commit 归档中为空，
 * 故 R2.3 以本文件替代，仅重绑 open / abort / exit 三个 C 符号。
 * 通过 LC_DYSYMTAB.indirectsymoff 正确索引间接符号表，
 * 用 vm_region_64 只读查询原页保护位，再用 mprotect 临时加写权限并恢复原保护位。
 * 未真机验证，本版仍不能进游戏。
 */
#include "fclce_fishhook.h"

#include <stddef.h>
#include <stdint.h>
#include <string.h>

#if defined(__APPLE__)
#include <mach/mach_init.h>
#include <mach/mach_port.h>
#include <mach/vm_map.h>
#include <mach/vm_region.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <sys/mman.h>
#include <unistd.h>

static int fclce_aligned_range(void *ptr, size_t size, uintptr_t *start, size_t *span) {
    uintptr_t pageSize = (uintptr_t)getpagesize();
    if (pageSize == 0) {
        return -1;
    }
    *start = (uintptr_t)ptr & ~(pageSize - 1);
    uintptr_t end = ((uintptr_t)ptr + size + pageSize - 1) & ~(pageSize - 1);
    if (end <= *start) {
        return -1;
    }
    *span = (size_t)(end - *start);
    return 0;
}

/** 用 vm_region_64 只读查询页保护位（不修改权限）；写权限的临时授予/恢复均由 mprotect 完成。 */
static int fclce_query_prot(void *ptr, size_t size, int *outProt) {
    uintptr_t start = 0;
    size_t span = 0;
    if (fclce_aligned_range(ptr, size, &start, &span) != 0) {
        return -1;
    }
    vm_address_t address = (vm_address_t)start;
    vm_size_t regionSize = 0;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t infoCount = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t objectName = MACH_PORT_NULL;
    kern_return_t kr = vm_region_64(mach_task_self(), &address, &regionSize,
                                    VM_REGION_BASIC_INFO_64,
                                    (vm_region_info_t)&info, &infoCount, &objectName);
    if (objectName != MACH_PORT_NULL) {
        (void)mach_port_deallocate(mach_task_self(), objectName);
    }
    if (kr != KERN_SUCCESS) {
        return -1;
    }
    *outProt = (int)info.protection;
    return 0;
}

static void fclce_restore_prot(void *ptr, size_t size, int prot) {
    uintptr_t start = 0;
    size_t span = 0;
    if (fclce_aligned_range(ptr, size, &start, &span) == 0) {
        (void)mprotect((void *)start, span, prot);
    }
}

static int fclce_rebind_image(
    const struct mach_header_64 *header,
    intptr_t slide,
    struct fclce_rebinding rebindings[],
    size_t nel
) {
    const uint8_t *cursor = (const uint8_t *)(header + 1);
    const struct symtab_command *symtab = NULL;
    const struct dysymtab_command *dysymtab = NULL;
    const struct segment_command_64 *dataSegment = NULL;

    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command *cmd = (const struct load_command *)cursor;
        if (cmd->cmdsize < sizeof(struct load_command)) {
            return 0;
        }
        if (cmd->cmd == LC_SYMTAB) {
            symtab = (const struct symtab_command *)cmd;
        } else if (cmd->cmd == LC_DYSYMTAB) {
            dysymtab = (const struct dysymtab_command *)cmd;
        } else if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)cmd;
            if (strcmp(seg->segname, "__DATA") == 0) {
                dataSegment = seg;
            }
        }
        cursor += cmd->cmdsize;
    }
    if (!symtab || !dysymtab || !dataSegment) {
        return 0;
    }

    const struct nlist_64 *symtabEntries =
        (const struct nlist_64 *)((uintptr_t)header + (uintptr_t)symtab->symoff + (uintptr_t)slide);
    const char *strtab = (const char *)((uintptr_t)header + (uintptr_t)symtab->stroff + (uintptr_t)slide);
    const uint32_t *indirectSymtab =
        (const uint32_t *)((uintptr_t)header + (uintptr_t)dysymtab->indirectsymoff + (uintptr_t)slide);
    if (!symtabEntries || !strtab || !indirectSymtab || symtab->nsyms == 0 || dysymtab->nindirectsyms == 0) {
        return 0;
    }

    const uint8_t *segCursor = (const uint8_t *)dataSegment + sizeof(struct segment_command_64);
    int total = 0;

    for (uint32_t s = 0; s < dataSegment->nsects; s++) {
        const struct section_64 *section = (const struct section_64 *)segCursor;
        segCursor += sizeof(struct section_64);
        if (strcmp(section->sectname, "__nl_symbol_ptr") != 0 &&
            strcmp(section->sectname, "__la_symbol_ptr") != 0) {
            continue;
        }
        uint32_t indirectBase = section->reserved1;
        uint32_t indirectCount = (uint32_t)(section->size / sizeof(uintptr_t));
        if (indirectCount == 0 || (uint64_t)indirectBase + indirectCount > dysymtab->nindirectsyms) {
            continue;
        }
        void **ptrs = (void **)((uintptr_t)header + (uintptr_t)section->addr + (uintptr_t)slide);
        int origProt = PROT_READ;
        if (fclce_query_prot(ptrs, section->size, &origProt) != 0) {
            continue;
        }
        uintptr_t pageStart = 0;
        size_t pageSpan = 0;
        if (fclce_aligned_range(ptrs, section->size, &pageStart, &pageSpan) != 0 ||
            mprotect((void *)pageStart, pageSpan, origProt | PROT_WRITE) != 0) {
            continue;
        }
        for (uint32_t j = 0; j < indirectCount; j++) {
            /* 真正的符号下标来自 LC_DYSYMTAB 的间接符号表，而非节内容。 */
            uint32_t symIndex = indirectSymtab[indirectBase + j];
            if ((symIndex & (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS)) != 0) {
                continue;
            }
            if (symIndex >= symtab->nsyms) {
                continue;
            }
            const struct nlist_64 *nl = &symtabEntries[symIndex];
            if ((nl->n_type & N_TYPE) == N_UNDF || nl->n_un.n_strx == 0 || nl->n_un.n_strx >= symtab->strsize) {
                continue;
            }
            const char *symName = strtab + nl->n_un.n_strx;
            if (symName[0] == '_') {
                symName++;
            }
            for (size_t r = 0; r < nel; r++) {
                if (strcmp(symName, rebindings[r].name) == 0) {
                    if (rebindings[r].replaced) {
                        *rebindings[r].replaced = ptrs[j];
                    }
                    ptrs[j] = rebindings[r].replacement;
                    total++;
                    break;
                }
            }
        }
        /* 恢复查询到的原保护位（如 RO 页仍保持 PROT_READ，不剥夺同页可写数据权限）。 */
        fclce_restore_prot(ptrs, section->size, origProt);
    }
    return total;
}

int fclce_rebind_symbols(struct fclce_rebinding rebindings[], size_t rebindings_nel) {
    if (!rebindings || rebindings_nel == 0) {
        return 0;
    }
    uint32_t imageCount = _dyld_image_count();
    int total = 0;
    for (uint32_t i = 0; i < imageCount; i++) {
        const struct mach_header_64 *header = (const struct mach_header_64 *)_dyld_get_image_header(i);
        if (!header || header->magic != MH_MAGIC_64) {
            continue;
        }
        total += fclce_rebind_image(header, _dyld_get_image_vmaddr_slide(i), rebindings, rebindings_nel);
    }
    return total;
}

#else

/* 非 Apple 平台（Linux 语法检查）不执行重绑定，返回 0。 */
int fclce_rebind_symbols(struct fclce_rebinding rebindings[], size_t rebindings_nel) {
    (void)rebindings;
    (void)rebindings_nel;
    return 0;
}

#endif
