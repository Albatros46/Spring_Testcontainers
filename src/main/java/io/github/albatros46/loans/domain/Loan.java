package io.github.albatros46.loans.domain;

import jakarta.persistence.*;
import java.time.Instant;

@Entity
@Table(name = "loan")
public class Loan {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "book_id", nullable = false)
    private Book book;

    @Column(name = "member_email", nullable = false, length = 255)
    private String memberEmail;

    @Column(name = "lent_at", nullable = false, updatable = false)
    private Instant lentAt;

    @Column(name = "returned_at")
    private Instant returnedAt;

    protected Loan() {
    }

    public Loan(Book book, String memberEmail) {
        this.book = book;
        this.memberEmail = memberEmail;
        this.lentAt = Instant.now();
        this.returnedAt = null;
    }

    public void giveBack() {
        if (returnedAt == null) {
            this.returnedAt = Instant.now();
        }
    }

    public Long getId() {
        return id;
    }

    public Book getBook() {
        return book;
    }

    public String getMemberEmail() {
        return memberEmail;
    }

    public Instant getLentAt() {
        return lentAt;
    }

    public Instant getReturnedAt() {
        return returnedAt;
    }
}
