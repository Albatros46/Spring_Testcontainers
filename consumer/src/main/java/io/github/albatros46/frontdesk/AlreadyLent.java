package io.github.albatros46.frontdesk;

public class AlreadyLent extends RuntimeException {
    public AlreadyLent(String message) {
        super(message);
    }
}

