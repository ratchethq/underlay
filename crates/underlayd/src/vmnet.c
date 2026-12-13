// The Mac's side of a bridged network card: a vmnet interface bridged to
// one of the Mac's own, and Ethernet frames passed between it and a
// datagram socket, whose other end is libkrun's. In C because vmnet's
// interface is made of blocks. See bridge.rs.
#include <dispatch/dispatch.h>
#include <errno.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <vmnet/vmnet.h>

// Frames taken from vmnet in one read.
#define BATCH 64

struct bridge {
    interface_ref iface;
    int fd;
    size_t max;
    uint8_t *frames;
    struct iovec iov[BATCH];
    struct vmpktdesc pkts[BATCH];
};

// The network's frames, to the guest. Only ever on the interface's queue.
static void to_guest(struct bridge *b) {
    for (;;) {
        for (int i = 0; i < BATCH; i++) {
            b->iov[i] = (struct iovec){b->frames + i * b->max, b->max};
            b->pkts[i] = (struct vmpktdesc){.vm_pkt_size = b->max, .vm_pkt_iov = &b->iov[i], .vm_pkt_iovcnt = 1};
        }
        int n = BATCH;
        if (vmnet_read(b->iface, b->pkts, &n) != VMNET_SUCCESS || n <= 0) return;
        // A guest that does not keep up loses frames, as on any card.
        for (int i = 0; i < n; i++) send(b->fd, b->iov[i].iov_base, b->pkts[i].vm_pkt_size, MSG_DONTWAIT);
    }
}

// The guest's frames, to the network.
static void *to_network(void *arg) {
    struct bridge *b = arg;
    uint8_t *frame = malloc(b->max);
    for (;;) {
        ssize_t len = recv(b->fd, frame, b->max, 0);
        if (len < 0 && errno == EINTR) continue;
        if (len <= 0) break;
        struct iovec iov = {frame, (size_t)len};
        struct vmpktdesc pkt = {.vm_pkt_size = (size_t)len, .vm_pkt_iov = &iov, .vm_pkt_iovcnt = 1};
        int n = 1;
        vmnet_write(b->iface, &pkt, &n);
    }
    free(frame);
    return NULL;
}

// Starts an interface bridged to `ifname` and passes frames between it and
// `fd` for as long as the process lives. The same `id`, 16 bytes, gets the
// same MAC address each time, which is written to `mac`. Returns 0, or
// vmnet's status: 1001 is also what a process without the
// com.apple.security.virtualization entitlement gets.
int underlay_vmnet_bridge(const char *ifname, const uint8_t *id, int fd, uint8_t mac[6]) {
    xpc_object_t want = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_uint64(want, vmnet_operation_mode_key, VMNET_BRIDGED_MODE);
    xpc_dictionary_set_string(want, vmnet_shared_interface_name_key, ifname);
    xpc_dictionary_set_uuid(want, vmnet_interface_id_key, id);

    struct bridge *b = calloc(1, sizeof *b);
    b->fd = fd;
    dispatch_queue_t queue = dispatch_queue_create("underlayd.bridge", DISPATCH_QUEUE_SERIAL);
    dispatch_semaphore_t started = dispatch_semaphore_create(0);
    __block vmnet_return_t status = VMNET_FAILURE;
    b->iface = vmnet_start_interface(want, queue, ^(vmnet_return_t s, xpc_object_t got) {
        status = s;
        if (s == VMNET_SUCCESS) {
            unsigned m[6] = {0};
            const char *text = xpc_dictionary_get_string(got, vmnet_mac_address_key);
            if (!text || sscanf(text, "%x:%x:%x:%x:%x:%x", &m[0], &m[1], &m[2], &m[3], &m[4], &m[5]) != 6)
                status = VMNET_FAILURE;
            for (int i = 0; i < 6; i++) mac[i] = (uint8_t)m[i];
            b->max = xpc_dictionary_get_uint64(got, vmnet_max_packet_size_key);
        }
        dispatch_semaphore_signal(started);
    });
    xpc_release(want);
    if (!b->iface) {
        free(b);
        return VMNET_FAILURE;
    }
    dispatch_semaphore_wait(started, DISPATCH_TIME_FOREVER);
    if (status == VMNET_SUCCESS && b->max == 0) status = VMNET_FAILURE;
    if (status != VMNET_SUCCESS) {
        // An interface that did not start has nothing to stop.
        free(b);
        return status;
    }

    b->frames = malloc(BATCH * b->max);
    vmnet_interface_set_event_callback(b->iface, VMNET_INTERFACE_PACKETS_AVAILABLE, queue,
                                       ^(interface_event_t event, xpc_object_t what) {
                                         (void)event;
                                         (void)what;
                                         to_guest(b);
                                       });
    pthread_t thread;
    pthread_create(&thread, NULL, to_network, b);
    pthread_detach(thread);
    return 0;
}
