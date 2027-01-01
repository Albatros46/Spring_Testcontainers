package io.github.albatros46.frontdesk;

public class BookNotFound extends RuntimeException {
    public BookNotFound(String message) {
        super(message);
    }
}

