#pragma once
int cl_open(const char *directory);
int cl_send(const char *directory, const char *data, int size);
int cl_receive(int socketFD, char *data, int capacity);
void cl_close(int socketFD);

// Optional read-only adapter for a local host. Fixed method and bounded response.
